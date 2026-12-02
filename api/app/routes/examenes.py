"""Servicio de exámenes: solicitudes (órdenes), toma de muestras y lista de trabajo del laboratorio."""
from flask import g, jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import MotivoSchema, SolicitudesQuery, SolicitudSchema, TrabajoQuery, VinculoCitaSchema
from ..security import (es_solo_paciente, laboratorista_id, medico_id, paciente_id, requiere, tiene_rol,
                        verificar_pertenencia)
from ..util import a_json, creado, filtros, pagina

blp = Blueprint("examenes", __name__, url_prefix="/api/solicitudes", description="Servicio de exámenes (solicitudes y muestras)")


def solicitud_detalle(solicitud_id: int) -> dict:
    s = azure.uno("SELECT * FROM laboratorio.vw_solicitudes_resumen WHERE solicitud_id = ?", solicitud_id)
    if not s:
        raise ApiError(404, "Solicitud no encontrada.", "NO_ENCONTRADO")
    verificar_pertenencia(s["paciente_id"])
    s["cita"] = azure.uno(
        "SELECT c.id AS cita_id, c.codigo, c.estado, c.motivo, f.fecha, f.hora_inicio "
        "FROM laboratorio.solicitudes_examen s JOIN agenda.citas c ON c.id = s.cita_id "
        "JOIN agenda.franjas_horarias f ON f.id = c.franja_id WHERE s.id = ?", solicitud_id)
    s["examenes"] = azure.consulta(
        "SELECT d.id AS detalle_id, t.id AS tipo_examen_id, t.codigo, t.nombre, d.precio_unitario, d.estado, "
        "d.codigo_muestra, d.fecha_toma_muestra, r.id AS resultado_id, r.estado AS estado_resultado "
        "FROM laboratorio.solicitud_detalle d JOIN laboratorio.tipos_examen t ON t.id = d.tipo_examen_id "
        "LEFT JOIN laboratorio.resultados r ON r.detalle_id = d.id WHERE d.solicitud_id = ? ORDER BY d.id", solicitud_id)
    if es_solo_paciente():  # el paciente no ve resultados aún no publicados
        for e in s["examenes"]:
            if e["estado_resultado"] not in ("PUBLICADO", "CORREGIDO"):
                e["resultado_id"] = e["estado_resultado"] = None
    s["pagos"] = azure.consulta("SELECT pago_id, codigo, estado, monto, metodo, referencia_externa, created_at, fecha_confirmacion, "
                                "motivo_rechazo FROM pagos.vw_pagos_resumen WHERE solicitud_id = ? ORDER BY pago_id",
                                solicitud_id)
    return s


@blp.route("", methods=["POST"])
@blp.arguments(SolicitudSchema)
@requiere("PACIENTE", "MEDICO", "LABORATORISTA", "ADMIN")
def crear(d):
    """Crea una solicitud de exámenes. Paciente: para sí mismo. Médico: queda como solicitante."""
    medico = None
    if es_solo_paciente():
        pid = paciente_id()
        if d["paciente_id"] not in (None, pid) or d["descuento"]:
            raise ApiError(403, "El paciente solo puede crear solicitudes propias y sin descuento.", "PROHIBIDO")
    else:
        pid = d["paciente_id"]
        if not pid:
            raise ApiError(422, "Indique paciente_id.", "VALIDACION")
        if tiene_rol("MEDICO") and g.claims.get("medico_id"):
            medico = medico_id()
        if d["descuento"] and not tiene_rol("ADMIN", "LABORATORISTA"):
            raise ApiError(403, "Solo el laboratorio puede aplicar descuentos.", "PROHIBIDO")
    # El procedimiento valida y vincula en la misma transacción que crea la solicitud.
    # Nunca se deduce una cita a partir del paciente o de la fecha.
    r = azure.sp("laboratorio.sp_crear_solicitud", paciente_id=pid,
                 examenes_json=a_json([{"tipo_examen_id": x} for x in d["examenes"]]),
                 medico_solicitante_id=medico, cita_id=d["cita_id"],
                 descuento=d["descuento"], observaciones=d["observaciones"])[0]
    return creado(solicitud_detalle(r["solicitud_id"]), f"/api/solicitudes/{r['solicitud_id']}")


@blp.route("")
@blp.arguments(SolicitudesQuery, location="query")
@requiere()
def listar(q):
    """Solicitudes propias (paciente) o todas (personal)."""
    pid = paciente_id() if es_solo_paciente() else q["paciente_id"]
    cond, params = filtros([("paciente_id = ?", pid), ("estado = ?", q["estado"])])
    base = "SELECT * FROM laboratorio.vw_solicitudes_resumen WHERE 1=1" + cond
    return jsonify(pagina(base, params, "solicitud_id DESC", q["page"], q["size"]))


@blp.route("/<int:solicitud_id>")
@requiere()
def obtener(solicitud_id):
    """Detalle de la solicitud: exámenes, estado de cada uno y pagos."""
    return jsonify(solicitud_detalle(solicitud_id))


@blp.route("/<int:solicitud_id>/cita", methods=["PUT"])
@blp.arguments(VinculoCitaSchema)
@requiere("MEDICO", "LABORATORISTA", "ADMIN")
def vincular_cita(d, solicitud_id):
    """Vincula, cambia o quita la cita antes de tomar muestras, sin modificar exámenes ni pagos.

    cita_anterior_id debe coincidir con el vínculo leído (null si no tenía cita).
    """
    solicitud_detalle(solicitud_id)
    azure.sp("laboratorio.sp_vincular_cita", solicitud_id=solicitud_id,
             cita_id=d["cita_id"], cita_anterior_id=d["cita_anterior_id"])
    return jsonify(solicitud_detalle(solicitud_id))


@blp.route("/<int:solicitud_id>/anular", methods=["POST"])
@blp.arguments(MotivoSchema)
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def anular(d, solicitud_id):
    """Anula una solicitud pendiente de pago."""
    solicitud_detalle(solicitud_id)  # pertenencia
    azure.sp("laboratorio.sp_anular_solicitud", solicitud_id=solicitud_id, motivo=d["motivo"])
    return jsonify(solicitud_detalle(solicitud_id))


@blp.route("/detalle/<int:detalle_id>/muestra", methods=["POST"])
@requiere("LABORATORISTA")
def registrar_muestra(detalle_id):
    """Registra la toma de muestra (solo solicitudes pagadas). Genera el código de muestra."""
    r = azure.sp("laboratorio.sp_registrar_muestra", detalle_id=detalle_id, laboratorista_id=laboratorista_id())[0]
    return jsonify(r)


@blp.route("/trabajo")
@blp.arguments(TrabajoQuery, location="query")
@requiere("LABORATORISTA", "ADMIN")
def lista_trabajo(q):
    """Lista de trabajo del laboratorio: exámenes pagados pendientes de muestra o de resultado.
    Los resultados ya registrados salen de esta lista y se validan en GET /api/resultados?estado=BORRADOR.
    Orden: de la solicitud más reciente a la más antigua (exámenes de una misma solicitud, juntos).
    Filtros: buscar (paciente, cédula, solicitud o examen), etapa (MUESTRA | RESULTADO) y área."""
    etapas = {"MUESTRA": "d.estado = 'PENDIENTE'", "RESULTADO": "d.estado IN ('MUESTRA_TOMADA','EN_ANALISIS')"}
    cond, params = filtros([("t.categoria_id = ?", q["categoria_id"])])
    if q["etapa"]:
        cond += " AND " + etapas[q["etapa"]]
    if q["buscar"]:
        cond += (" AND (CONCAT(p.nombres, ' ', p.apellidos) LIKE ? OR p.cedula LIKE ? "
                 "OR s.codigo LIKE ? OR t.nombre LIKE ?)")
        params += [f"%{q['buscar']}%"] * 4
    base = ("SELECT d.id AS detalle_id, d.estado, d.codigo_muestra, s.id AS solicitud_id, s.codigo AS solicitud, "
            "p.cedula, CONCAT(p.nombres, ' ', p.apellidos) AS paciente, t.id AS tipo_examen_id, "
            "t.nombre AS examen, c.nombre AS categoria, r.id AS resultado_id, r.estado AS estado_resultado, s.created_at "
            "FROM laboratorio.solicitud_detalle d JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id "
            "JOIN clinica.pacientes p ON p.id = s.paciente_id JOIN laboratorio.tipos_examen t ON t.id = d.tipo_examen_id "
            "JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id "
            "LEFT JOIN laboratorio.resultados r ON r.detalle_id = d.id "
            "WHERE s.estado IN ('PAGADA','EN_PROCESO') AND (d.estado IN ('PENDIENTE','MUESTRA_TOMADA','EN_ANALISIS')) "
            "AND r.id IS NULL" + cond)
    return jsonify(pagina(base, params, "s.created_at DESC, s.id DESC, d.id",
                          q["page"], q["size"]))
