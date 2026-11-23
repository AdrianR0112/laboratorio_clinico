"""Servicio de pagos: solicitud de pago idempotente, confirmación (webhook / polling / simulación /
manual), rechazos y expiración."""
import json
import re
import uuid

from flask import current_app, g, jsonify, request
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import ConfirmarManualSchema, PagoSchema, PagosQuery, SimularPagoSchema
from ..security import es_solo_paciente, paciente_id, requiere, verificar_pertenencia
from ..services import pasarelas
from ..util import a_json, creado, filtros, pagina

blp = Blueprint("pagos", __name__, url_prefix="/api/pagos", description="Servicio de pagos (sandbox)")

_SQL_PAGO = ("SELECT p.id AS pago_id, p.codigo, p.estado, p.monto, p.moneda, m.codigo AS metodo, m.es_pasarela, "
             "p.referencia_externa, p.url_checkout, p.motivo_rechazo, p.fecha_expiracion, p.fecha_confirmacion, "
             "p.created_at, p.solicitud_id, s.codigo AS solicitud_codigo, s.estado AS estado_solicitud, p.paciente_id "
             "FROM pagos.pagos p JOIN pagos.metodos_pago m ON m.id = p.metodo_id "
             "JOIN laboratorio.solicitudes_examen s ON s.id = p.solicitud_id")


def _pago(pago_id: int, eventos: bool = True) -> dict:
    p = azure.uno(_SQL_PAGO + " WHERE p.id = ?", pago_id)
    if not p:
        raise ApiError(404, "Pago no encontrado.", "NO_ENCONTRADO")
    verificar_pertenencia(p["paciente_id"])
    if eventos:
        p["eventos"] = azure.consulta("SELECT id, estado_anterior, estado_nuevo, origen, evento_externo_id, created_at "
                                      "FROM pagos.pago_eventos WHERE pago_id = ? ORDER BY id", pago_id)
    return p


def _confirmar(pago_id, estado, origen, evento_id=None, payload=None, motivo=None) -> dict:
    return azure.sp("pagos.sp_confirmar_pago", pago_id=pago_id, estado_nuevo=estado, origen=origen,
                    evento_externo_id=evento_id, payload_json=a_json(payload) if payload else None,
                    motivo_rechazo=motivo)[0]


@blp.route("", methods=["POST"])
@blp.arguments(PagoSchema)
@blp.doc(parameters=[{"in": "header", "name": "Idempotency-Key", "required": True, "schema": {"type": "string"},
                      "description": "Clave única por intento de pago (reintentos devuelven el mismo pago)."}])
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def iniciar(d):
    """Registra una solicitud de pago. Idempotente por la cabecera Idempotency-Key."""
    clave = request.headers.get("Idempotency-Key", "").strip()
    if not re.fullmatch(r"[A-Za-z0-9_\-:.]{8,50}", clave):
        raise ApiError(400, "Cabecera Idempotency-Key obligatoria (8-50 caracteres alfanuméricos).", "IDEMPOTENCY_KEY")
    sol = azure.uno("SELECT id, paciente_id, codigo, total FROM laboratorio.solicitudes_examen WHERE id = ?", d["solicitud_id"])
    if not sol:
        raise ApiError(404, "Solicitud no encontrada.", "NO_ENCONTRADO")
    verificar_pertenencia(sol["paciente_id"])
    if es_solo_paciente() and d["metodo"] == "EFECTIVO":
        raise ApiError(422, "El pago en efectivo solo se registra en ventanilla.", "VALIDACION")

    r = azure.sp("pagos.sp_iniciar_pago", solicitud_id=d["solicitud_id"], metodo_codigo=d["metodo"],
                 idempotency_key=f"u{g.usuario_id}:{clave}",
                 minutos_expiracion=current_app.config["PAGO_MINUTOS_EXPIRACION"])[0]
    pago = _pago(r["pago_id"], eventos=False)
    if pago["paciente_id"] != sol["paciente_id"] or pago["solicitud_id"] != sol["id"]:
        raise ApiError(409, "La Idempotency-Key ya fue usada para otro pago.", "IDEMPOTENCY_KEY_REUTILIZADA")

    checkout = None
    if not r["reutilizado"] and pago["estado"] == "PENDIENTE":
        checkout = pasarelas.iniciar_checkout(pago, d["metodo"], f"Exámenes de laboratorio {sol['codigo']}")
        if checkout["referencia"]:
            azure.sp("pagos.sp_asignar_referencia_pago", pago_id=pago["pago_id"],
                     referencia_externa=checkout["referencia"], url_checkout=checkout["url"])
        pago = _pago(r["pago_id"])
    elif d["metodo"] in pasarelas.MANUALES:
        checkout = pasarelas.iniciar_checkout(pago, d["metodo"], "")
    resp = jsonify({"pago": pago, "checkout": checkout, "reutilizado": bool(r["reutilizado"])})
    resp.status_code = 200 if r["reutilizado"] else 201
    if r["reutilizado"]:
        resp.headers["Idempotent-Replayed"] = "true"
    return resp


@blp.route("")
@blp.arguments(PagosQuery, location="query")
@requiere()
def listar(q):
    pid = paciente_id() if es_solo_paciente() else None
    cond, params = filtros([("paciente_id = ?", pid), ("estado = ?", q["estado"]), ("solicitud_id = ?", q["solicitud_id"])])
    base = "SELECT * FROM pagos.vw_pagos_resumen WHERE 1=1" + cond
    return jsonify(pagina(base, params, "pago_id DESC", q["page"], q["size"]))


@blp.route("/<int:pago_id>")
@requiere()
def obtener(pago_id):
    """Detalle del pago con su historial de eventos (trazabilidad)."""
    return jsonify(_pago(pago_id))


@blp.route("/<int:pago_id>/estado")
@requiere()
def consultar_estado(pago_id):
    """Consulta la confirmación del pago. Con Stripe activo consulta la pasarela (polling) y actualiza el estado."""
    p = _pago(pago_id, eventos=False)
    if p["estado"] in ("PENDIENTE", "PROCESANDO") and (p["referencia_externa"] or "").startswith("cs_") \
            and pasarelas.stripe_activo():
        s = pasarelas.consultar_stripe(p["referencia_externa"])
        if s.get("payment_status") == "paid":
            _confirmar(pago_id, "APROBADO", "POLLING", f"poll_{s['id']}_paid", {"status": s.get("status")})
        elif s.get("status") == "expired":
            _confirmar(pago_id, "EXPIRADO", "POLLING", f"poll_{s['id']}_expired", {"status": "expired"},
                       "La sesión de pago expiró en la pasarela")
    return jsonify(_pago(pago_id))


@blp.route("/<int:pago_id>/simular", methods=["POST"])
@blp.arguments(SimularPagoSchema)
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def simular(d, pago_id):
    """Sandbox simulado: emula la respuesta de la pasarela (equivale a recibir su webhook)."""
    p = _pago(pago_id, eventos=False)
    if not (p["referencia_externa"] or "").startswith("SIM-"):
        raise ApiError(422, "Este pago no usa la pasarela simulada.", "VALIDACION")
    if d.get("tarjeta_prueba"):
        estado, motivo = pasarelas.TARJETAS_PRUEBA.get(d["tarjeta_prueba"], ("RECHAZADO", "Tarjeta no válida en sandbox"))
    else:
        estado, motivo = d["resultado"], d.get("motivo") or (None if d["resultado"] == "APROBADO" else "Rechazado en sandbox")
    evento = f"sim_{uuid.uuid4().hex}"
    payload = {"tipo": "sandbox.simulado", "referencia": p["referencia_externa"], "resultado": estado,
               "tarjeta": f"****{d['tarjeta_prueba'][-4:]}" if d.get("tarjeta_prueba") else None}
    r = _confirmar(pago_id, estado, "WEBHOOK", evento, payload, motivo)
    return jsonify({"resultado": r, "pago": _pago(pago_id)})


@blp.route("/<int:pago_id>/confirmar-manual", methods=["POST"])
@blp.arguments(ConfirmarManualSchema)
@requiere("LABORATORISTA", "ADMIN")
def confirmar_manual(d, pago_id):
    """Confirma o rechaza una transferencia / QR / efectivo tras verificar el comprobante."""
    p = _pago(pago_id, eventos=False)
    if p["metodo"] not in pasarelas.MANUALES:
        raise ApiError(422, "Solo los pagos por transferencia, QR o efectivo se confirman manualmente.", "VALIDACION")
    r = _confirmar(pago_id, "APROBADO" if d["aprobado"] else "RECHAZADO", "MANUAL", None,
                   {"comprobante": d.get("comprobante"), "verificado_por": g.claims.get("email")}, d.get("motivo"))
    return jsonify({"resultado": r, "pago": _pago(pago_id)})


@blp.route("/webhook/stripe", methods=["POST"])
@blp.doc(security=[])
def webhook_stripe():
    """Webhook de Stripe (modo prueba). Verifica la firma; idempotente por id de evento."""
    secreto = current_app.config.get("STRIPE_WEBHOOK_SECRET")
    if not secreto:
        raise ApiError(404, "Webhook de Stripe no configurado.", "NO_CONFIGURADO")
    cuerpo = request.get_data()
    pasarelas.verificar_firma_stripe(cuerpo, request.headers.get("Stripe-Signature", ""), secreto)
    ev = json.loads(cuerpo)
    obj = ev.get("data", {}).get("object", {})
    pago_id = int(obj.get("metadata", {}).get("pago_id") or obj.get("client_reference_id") or 0)
    destino = {"checkout.session.completed": "APROBADO" if obj.get("payment_status") == "paid" else None,
               "checkout.session.async_payment_succeeded": "APROBADO",
               "checkout.session.async_payment_failed": "RECHAZADO",
               "checkout.session.expired": "EXPIRADO"}.get(ev.get("type"))
    if not pago_id or not destino:
        return jsonify({"recibido": True, "procesado": False})
    r = azure.sp("pagos.sp_confirmar_pago", pago_id=pago_id, estado_nuevo=destino, origen="WEBHOOK",
                 evento_externo_id=ev["id"], payload_json=a_json({"type": ev["type"], "session": obj.get("id")}),
                 motivo_rechazo=None if destino == "APROBADO" else f"Stripe: {ev['type']}")[0]
    return jsonify({"recibido": True, **r})


@blp.route("/expirar", methods=["POST"])
@requiere("ADMIN")
def expirar():
    """Ejecuta el job de expiración de pagos no confirmados (también lo corre el worker)."""
    return jsonify(azure.sp("pagos.sp_expirar_pagos_pendientes")[0])
