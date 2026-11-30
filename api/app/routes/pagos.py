"""Servicio de pagos: PayPal Sandbox (Orders API v2) y transferencia bancaria / QR verificados por el laboratorio.

Flujo PayPal:  POST /api/pagos  ->  el paciente aprueba en sandbox.paypal.com  ->  PayPal redirige a
GET /api/pagos/paypal/retorno  ->  la API captura la orden y redirige al portal del paciente.
Respaldo: GET /api/pagos/{id}/estado (polling) y POST /api/pagos/webhook/paypal (con dominio público).

Flujo transferencia/QR:  POST /api/pagos (instrucciones)  ->  POST /api/pagos/{id}/comprobante (paciente)
->  POST /api/pagos/{id}/confirmar-manual (laboratorista/administrador).
"""
import re

from flask import Response, current_app, g, jsonify, redirect, request
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import ComprobanteSchema, ConfirmarManualSchema, PagoSchema, PagosQuery
from ..security import es_solo_paciente, paciente_id, requiere, verificar_pertenencia
from ..services import pasarelas
from ..util import a_json, filtros, pagina

blp = Blueprint("pagos", __name__, url_prefix="/api/pagos",
                description="Servicio de pagos: PayPal Sandbox, transferencia bancaria y QR")

_SQL_PAGO = ("SELECT p.id AS pago_id, p.codigo, p.estado, p.monto, p.moneda, m.codigo AS metodo, m.es_pasarela, "
             "p.referencia_externa, p.url_checkout, p.motivo_rechazo, p.fecha_expiracion, p.fecha_confirmacion, "
             "p.created_at, p.solicitud_id, s.codigo AS solicitud_codigo, s.estado AS estado_solicitud, p.paciente_id "
             "FROM pagos.pagos p JOIN pagos.metodos_pago m ON m.id = p.metodo_id "
             "JOIN laboratorio.solicitudes_examen s ON s.id = p.solicitud_id")

_ABIERTOS = ("PENDIENTE", "PROCESANDO")


def _pago_sin_validar(pago_id: int) -> dict | None:
    return azure.uno(_SQL_PAGO + " WHERE p.id = ?", pago_id)


def _pago(pago_id: int, eventos: bool = True) -> dict:
    p = _pago_sin_validar(pago_id)
    if not p:
        raise ApiError(404, "Pago no encontrado.", "NO_ENCONTRADO")
    verificar_pertenencia(p["paciente_id"])
    if eventos:
        p["eventos"] = azure.consulta("SELECT id, estado_anterior, estado_nuevo, origen, evento_externo_id, payload_json, "
                                      "created_at FROM pagos.pago_eventos WHERE pago_id = ? ORDER BY id", pago_id)
    return p


def _confirmar(pago_id, estado, origen, evento_id=None, payload=None, motivo=None) -> dict:
    return azure.sp("pagos.sp_confirmar_pago", pago_id=pago_id, estado_nuevo=estado, origen=origen,
                    evento_externo_id=evento_id, payload_json=a_json(payload) if payload else None,
                    motivo_rechazo=motivo)[0]


def _aplicar_resultado_paypal(p: dict, resultado: tuple, origen: str) -> str:
    """Registra en la BD el resultado de una captura/consulta de PayPal. Devuelve el estado final del pago."""
    estado, motivo, captura_id, payload = resultado
    if estado == "PENDIENTE":
        return p["estado"]
    evento = f"paypal_{'captura' if estado == 'APROBADO' else 'rechazo'}_{captura_id or p['referencia_externa']}"
    return _confirmar(p["pago_id"], estado, origen, evento, payload, motivo)["estado"]


# --------------------------------------------------------------------------- iniciar / consultar
@blp.route("", methods=["POST"])
@blp.arguments(PagoSchema)
@blp.doc(parameters=[{"in": "header", "name": "Idempotency-Key", "required": True, "schema": {"type": "string"},
                      "description": "Clave única por intento de pago (reintentos devuelven el mismo pago)."}])
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def iniciar(d):
    """Registra un intento de pago (idempotente por Idempotency-Key).

    PAYPAL_SANDBOX devuelve `checkout.url` (aprobación en PayPal); TRANSFERENCIA/QR devuelven las instrucciones."""
    clave = request.headers.get("Idempotency-Key", "").strip()
    if not re.fullmatch(r"[A-Za-z0-9_\-:.]{8,50}", clave):
        raise ApiError(400, "Cabecera Idempotency-Key obligatoria (8-50 caracteres alfanuméricos).", "IDEMPOTENCY_KEY")
    sol = azure.uno("SELECT id, paciente_id, codigo, total FROM laboratorio.solicitudes_examen WHERE id = ?", d["solicitud_id"])
    if not sol:
        raise ApiError(404, "Solicitud no encontrada.", "NO_ENCONTRADO")
    verificar_pertenencia(sol["paciente_id"])
    if es_solo_paciente() and d["metodo"] not in pasarelas.DEL_PACIENTE:
        raise ApiError(422, "El pago en efectivo solo se registra en ventanilla.", "VALIDACION")
    if d["metodo"] == "PAYPAL_SANDBOX" and not pasarelas.paypal_configurado():
        raise ApiError(503, "PayPal no está disponible en este momento.", "PASARELA_NO_CONFIGURADA")

    cfg = current_app.config
    minutos = cfg["PAGO_MINUTOS_EXPIRACION"] if d["metodo"] in pasarelas.PASARELAS else cfg["PAGO_HORAS_EXPIRACION_MANUAL"] * 60
    r = azure.sp("pagos.sp_iniciar_pago", solicitud_id=d["solicitud_id"], metodo_codigo=d["metodo"],
                 idempotency_key=f"u{g.usuario_id}:{clave}", minutos_expiracion=minutos)[0]
    pago = _pago(r["pago_id"], eventos=False)
    if pago["paciente_id"] != sol["paciente_id"] or pago["solicitud_id"] != sol["id"]:
        raise ApiError(409, "La Idempotency-Key ya fue usada para otro pago.", "IDEMPOTENCY_KEY_REUTILIZADA")

    checkout = None
    if d["metodo"] in pasarelas.PASARELAS:
        if pago["estado"] in _ABIERTOS and not pago["referencia_externa"]:
            checkout = pasarelas.crear_orden_paypal(pago, f"Exámenes de laboratorio {sol['codigo']}")
            azure.sp("pagos.sp_asignar_referencia_pago", pago_id=pago["pago_id"], referencia_externa=checkout["referencia"],
                     url_checkout=checkout["url"], payload_json=a_json({"orden_paypal": checkout["referencia"]}))
            pago = _pago(r["pago_id"], eventos=False)
        elif pago["estado"] in _ABIERTOS:    # intento abierto reutilizado: misma orden de PayPal
            checkout = {"referencia": pago["referencia_externa"], "url": pago["url_checkout"],
                        "modo": "PAYPAL_SANDBOX", "instrucciones": None}
    else:
        checkout = pasarelas.instrucciones_manuales(pago, d["metodo"])

    resp = jsonify({"pago": pago, "checkout": checkout, "reutilizado": bool(r["reutilizado"])})
    resp.status_code = 200 if r["reutilizado"] else 201
    if r["reutilizado"]:
        resp.headers["Idempotent-Replayed"] = "true"
    return resp


@blp.route("/metodos")
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def metodos_disponibles():
    """Medios de pago habilitados en la base de datos para el usuario autenticado."""
    metodos = azure.consulta(
        "SELECT codigo, nombre FROM pagos.metodos_pago WHERE activo = 1 ORDER BY id"
    )
    if es_solo_paciente():
        metodos = [m for m in metodos if m["codigo"] != "EFECTIVO"]
    return jsonify(metodos)


@blp.route("")
@blp.arguments(PagosQuery, location="query")
@requiere()
def listar(q):
    pid = paciente_id() if es_solo_paciente() else None
    cond, params = filtros([("paciente_id = ?", pid), ("estado = ?", q["estado"]), ("solicitud_id = ?", q["solicitud_id"]),
                            ("metodo = ?", q["metodo"])])
    base = "SELECT * FROM pagos.vw_pagos_resumen WHERE 1=1" + cond
    return jsonify(pagina(base, params, "pago_id DESC", q["page"], q["size"]))


@blp.route("/<int:pago_id>")
@requiere()
def obtener(pago_id):
    """Detalle del pago con su historial de eventos (trazabilidad)."""
    p = _pago(pago_id)
    if p["metodo"] in pasarelas.MANUALES and p["estado"] in _ABIERTOS:
        p["instrucciones"] = pasarelas.instrucciones_manuales(p, p["metodo"])["instrucciones"]
    return jsonify(p)


@blp.route("/<int:pago_id>/estado")
@requiere()
def consultar_estado(pago_id):
    """Polling: para PayPal consulta la orden y, si el comprador ya la aprobó, la captura."""
    p = _pago(pago_id, eventos=False)
    if p["metodo"] in pasarelas.PASARELAS and p["estado"] in _ABIERTOS and p["referencia_externa"]:
        _aplicar_resultado_paypal(p, pasarelas.estado_orden_paypal(p["referencia_externa"], p), "POLLING")
    return jsonify(_pago(pago_id))


# --------------------------------------------------------------------------- PayPal: retorno del comprador
def _ir_al_portal(p: dict | None, resultado: str):
    portal = current_app.config["PORTAL_PACIENTE_URL"]
    if not p:
        return redirect(f"{portal}/#/paciente/solicitudes?pago={resultado}", code=302)
    return redirect(f"{portal}/#/paciente/solicitudes/{p['solicitud_id']}?pago={resultado}", code=302)


def _pago_por_orden(order_id: str) -> dict | None:
    if not re.fullmatch(r"[A-Z0-9]{10,40}", order_id or ""):
        return None
    return azure.uno(_SQL_PAGO + " WHERE p.referencia_externa = ? AND m.codigo = 'PAYPAL_SANDBOX'", order_id)


@blp.route("/paypal/retorno")
@blp.doc(security=[], parameters=[{"in": "query", "name": "token", "schema": {"type": "string"}, "required": True,
                                   "description": "Id de la orden de PayPal"}])
def paypal_retorno():
    """return_url de PayPal: captura la orden aprobada (del lado del servidor) y redirige al portal del paciente."""
    p = _pago_por_orden(request.args.get("token", ""))
    if not p:
        return _ir_al_portal(None, "desconocido")
    if p["estado"] not in _ABIERTOS:   # ya confirmado (webhook/polling) o expirado: no se vuelve a cobrar
        return _ir_al_portal(p, {"APROBADO": "aprobado"}.get(p["estado"], p["estado"].lower()))
    try:
        estado = _aplicar_resultado_paypal(p, pasarelas.capturar_orden_paypal(p["referencia_externa"], p), "WEBHOOK")
    except ApiError:
        return _ir_al_portal(p, "pendiente")
    return _ir_al_portal(p, {"APROBADO": "aprobado", "RECHAZADO": "rechazado"}.get(estado, "pendiente"))


@blp.route("/paypal/cancelado")
@blp.doc(security=[])
def paypal_cancelado():
    """cancel_url de PayPal: el comprador abandonó el pago -> RECHAZADO (puede reintentar)."""
    p = _pago_por_orden(request.args.get("token", ""))
    if p and p["estado"] in _ABIERTOS:
        _confirmar(p["pago_id"], "RECHAZADO", "WEBHOOK", f"paypal_cancelado_{p['referencia_externa']}",
                   {"orden": p["referencia_externa"], "accion": "cancelado_por_comprador"},
                   "Pago cancelado por el paciente en PayPal")
    return _ir_al_portal(p, "cancelado")


@blp.route("/webhook/paypal", methods=["POST"])
@blp.doc(security=[])
def webhook_paypal():
    """Webhook de PayPal (requiere dominio público y PAYPAL_WEBHOOK_ID). Verifica la firma con PayPal."""
    if not current_app.config.get("PAYPAL_WEBHOOK_ID"):
        raise ApiError(404, "Webhook de PayPal no configurado.", "NO_CONFIGURADO")
    ev = request.get_json(silent=True) or {}
    if not pasarelas.verificar_webhook_paypal(request.headers, ev):
        raise ApiError(400, "Firma de webhook inválida.", "FIRMA_INVALIDA")
    rec = ev.get("resource") or {}
    destino = {"PAYMENT.CAPTURE.COMPLETED": "APROBADO", "PAYMENT.CAPTURE.DENIED": "RECHAZADO"}.get(ev.get("event_type"))
    pago_id = int(rec.get("custom_id") or 0)
    if not destino or not pago_id:
        return jsonify({"recibido": True, "procesado": False})
    evento = f"paypal_{'captura' if destino == 'APROBADO' else 'rechazo'}_{rec.get('id')}"
    r = _confirmar(pago_id, destino, "WEBHOOK", evento, {"type": ev.get("event_type"), "captura": rec.get("id")},
                   None if destino == "APROBADO" else "PayPal denegó la captura")
    return jsonify({"recibido": True, **r})


# --------------------------------------------------------------------------- transferencia / QR
@blp.route("/<int:pago_id>/qr")
@requiere()
def qr(pago_id):
    """Imagen PNG del código QR de pago (método QR)."""
    p = _pago(pago_id, eventos=False)
    if p["metodo"] != "QR":
        raise ApiError(422, "Este pago no es por código QR.", "VALIDACION")
    return Response(pasarelas.qr_png(p), mimetype="image/png", headers={"Cache-Control": "private, max-age=300"})


@blp.route("/<int:pago_id>/comprobante", methods=["POST"])
@blp.arguments(ComprobanteSchema)
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def comprobante(d, pago_id):
    """El paciente reporta el comprobante de su transferencia/QR; el pago queda PROCESANDO hasta que el
    laboratorio lo verifique."""
    p = _pago(pago_id, eventos=False)
    if p["metodo"] not in ("TRANSFERENCIA", "QR"):
        raise ApiError(422, "Solo los pagos por transferencia o QR llevan comprobante.", "VALIDACION")
    azure.sp("pagos.sp_asignar_referencia_pago", pago_id=pago_id, referencia_externa=d["numero"], url_checkout=None,
             payload_json=a_json({"comprobante": d["numero"], "banco_origen": d["banco_origen"],
                                  "fecha_pago": d["fecha"], "reportado_por": g.claims.get("email")}))
    return jsonify(_pago(pago_id))


@blp.route("/<int:pago_id>/confirmar-manual", methods=["POST"])
@blp.arguments(ConfirmarManualSchema)
@requiere("LABORATORISTA", "ADMIN")
def confirmar_manual(d, pago_id):
    """Confirma o rechaza una transferencia / QR / efectivo tras verificar el comprobante."""
    p = _pago(pago_id, eventos=False)
    if p["metodo"] not in pasarelas.MANUALES:
        raise ApiError(422, "Solo los pagos por transferencia, QR o efectivo se confirman manualmente.", "VALIDACION")
    if p["estado"] not in _ABIERTOS:
        raise ApiError(409, f"El pago ya está {p['estado']}.", "ESTADO_PAGO")
    if d["aprobado"] and not (d.get("comprobante") or p["referencia_externa"]):
        raise ApiError(422, "Indique el número de comprobante o recibo.", "VALIDACION")
    r = _confirmar(pago_id, "APROBADO" if d["aprobado"] else "RECHAZADO", "MANUAL", None,
                   {"comprobante": d.get("comprobante") or p["referencia_externa"], "verificado_por": g.claims.get("email")},
                   d.get("motivo"))
    return jsonify({"resultado": r, "pago": _pago(pago_id)})


@blp.route("/expirar", methods=["POST"])
@requiere("ADMIN")
def expirar():
    """Ejecuta el job de expiración de pagos no confirmados (también lo corre el worker)."""
    return jsonify(azure.sp("pagos.sp_expirar_pagos_pendientes")[0])
