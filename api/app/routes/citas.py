"""Consultas médicas gratuitas, con agenda propia y reserva concurrente."""
from datetime import timedelta

from flask import jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..db.concurrencia import transaccion
from ..errors import ApiError
from ..schemas import (AsignarMedicoSchema, CancelarCitaSchema, CitasQuery, EstadoCitaSchema,
                       FranjasQuery, GenerarFranjasSchema, ReservaSchema)
from ..security import (es_solo_paciente, etag, if_match, medico_id, paciente_id,
                        requiere, tiene_rol, verificar_pertenencia)
from ..util import con_contingencia, filtros, pagina

blp = Blueprint("citas", __name__, url_prefix="/api/citas", description="Consultas médicas gratuitas")

_SQL_CITA = ("SELECT v.*, c.row_ver FROM agenda.vw_citas_detalle v "
             "JOIN agenda.citas c ON c.id = v.cita_id")


def _medico_propio():
    return medico_id() if tiene_rol("MEDICO") and not tiene_rol("ADMIN") else None


def _cita(cita_id):
    c = azure.uno(_SQL_CITA + " WHERE v.cita_id = ?", cita_id)
    if not c:
        raise ApiError(404, "Consulta no encontrada.", "NO_ENCONTRADO")
    verificar_pertenencia(c["paciente_id"])
    propio = _medico_propio()
    if propio is not None and c["medico_id"] != propio:
        raise ApiError(404, "Consulta no encontrada.", "NO_ENCONTRADO")
    return c


def _con_etag(c, status=200):
    rv = c.pop("row_ver", None)
    resp = jsonify(c)
    resp.status_code = status
    if rv:
        resp.headers["ETag"] = etag(rv)
    return resp


@blp.route("/medicos")
@blp.doc(security=[])
def medicos():
    """Directorio público mínimo de médicos activos para elegir una consulta."""
    return jsonify(azure.consulta(
        "SELECT m.id AS medico_id, CONCAT(m.nombres, N' ', m.apellidos) AS medico, e.nombre AS especialidad "
        "FROM clinica.medicos m JOIN clinica.especialidades e ON e.id=m.especialidad_id "
        "JOIN seguridad.vw_usuarios_roles u ON u.usuario_id=m.usuario_id "
        "WHERE m.activo=1 AND u.activo=1 ORDER BY m.apellidos,m.nombres,m.id"))


@blp.route("/franjas")
@blp.arguments(FranjasQuery, location="query")
@blp.doc(security=[])
def franjas(q):
    """Horarios disponibles del médico elegido. Una consulta simultánea por médico; cupo general del centro."""
    medico = azure.uno(
        "SELECT m.id FROM clinica.medicos m JOIN seguridad.vw_usuarios_roles u ON u.usuario_id=m.usuario_id "
        "WHERE m.id=? AND m.activo=1 AND u.activo=1", q["medico_id"])
    if not medico:
        raise ApiError(404, "Médico no disponible.", "NO_ENCONTRADO")
    # Mismo reloj y zona que fn_ahora_local, sin exigir EXECUTE sobre funciones de dbo.
    desde = q["desde"] or azure.uno(
        "SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'SA Pacific Standard Time' AS DATE) AS hoy")["hoy"]
    hasta = q["hasta"] or desde + timedelta(days=14)
    if hasta < desde or (hasta - desde).days > 31:
        raise ApiError(422, "El rango debe ser de hasta 31 días y terminar después del inicio.", "VALIDACION")
    filas = azure.consulta(
        "SELECT f.franja_id,f.fecha,f.hora_inicio,f.hora_fin,1 AS cupos_libres "
        "FROM agenda.vw_franjas_disponibles f WHERE f.fecha BETWEEN ? AND ? "
        "AND NOT EXISTS (SELECT 1 FROM agenda.citas c JOIN agenda.franjas_horarias h ON h.id=c.franja_id "
        "WHERE c.medico_id=? AND c.estado IN ('RESERVADA','CONFIRMADA','ATENDIDA') "
        "AND h.fecha=f.fecha AND h.hora_inicio<f.hora_fin AND h.hora_fin>f.hora_inicio) "
        "ORDER BY f.fecha,f.hora_inicio", desde, hasta, q["medico_id"])
    return jsonify({"desde": desde, "hasta": hasta, "medico_id": q["medico_id"], "franjas": filas})


@blp.route("/franjas/generar", methods=["POST"])
@blp.arguments(GenerarFranjasSchema)
@requiere("ADMIN")
def generar_franjas(d):
    """Genera los horarios generales del centro utilizados por los médicos activos."""
    with transaccion("admin:generar-franjas") as db:
        return jsonify(db.sp("agenda.sp_generar_franjas", desde=d["desde"], hasta=d["hasta"])[0])


@blp.route("", methods=["POST"])
@blp.arguments(ReservaSchema)
@requiere("PACIENTE", "MEDICO", "ADMIN")
def reservar(d):
    """Reserva gratuita con médico obligatorio; no crea solicitudes ni pagos de exámenes."""
    if es_solo_paciente():
        pid, canal = paciente_id(), "WEB_FLUTTER"
        if d["paciente_id"] not in (None, pid):
            raise ApiError(403, "Un paciente solo puede reservar para sí mismo.", "PROHIBIDO")
    else:
        if not d["paciente_id"]:
            raise ApiError(422, "Indique paciente_id.", "VALIDACION")
        pid, canal = d["paciente_id"], "ANGULAR"
    propio = _medico_propio()
    if propio is not None and propio != d["medico_id"]:
        raise ApiError(403, "Solo puede reservar en su propia agenda.", "PROHIBIDO")
    r = azure.sp("agenda.sp_reservar_cita", paciente_id=pid, franja_id=d["franja_id"],
                 medico_id=d["medico_id"], motivo=d["motivo"], canal=canal)[0]
    return _con_etag(_cita(r["cita_id"]), 201)


@blp.route("")
@blp.arguments(CitasQuery, location="query")
@requiere("PACIENTE", "MEDICO", "ADMIN")
def listar(q):
    """Paciente: sus consultas. Médico: solo su agenda. Administrador: todas, incluidas anteriores sin médico."""
    pid = paciente_id() if es_solo_paciente() else q["paciente_id"]
    propio = _medico_propio()
    if propio is not None and q["medico_id"] not in (None, propio):
        raise ApiError(403, "Solo puede consultar su propia agenda.", "PROHIBIDO")
    mid = propio if propio is not None else q["medico_id"]

    def desde_azure():
        cond, params = filtros([("v.paciente_id = ?", pid), ("v.medico_id = ?", mid),
                                ("v.estado = ?", q["estado"]), ("v.fecha = ?", q["fecha"])])
        return pagina("SELECT v.* FROM agenda.vw_citas_detalle v WHERE 1=1" + cond, params,
                      "v.fecha DESC, v.hora_inicio DESC, v.cita_id DESC", q["page"], q["size"])

    def desde_supabase():
        if not es_solo_paciente():
            raise ApiError(503, "En contingencia solo se consultan las citas propias del paciente.", "MODO_CONTINGENCIA")
        items = contingencia.citas_paciente(pid)
        items = [c for c in items if (not mid or c.get("medico_id") == mid)
                 and (not q["estado"] or c["estado"] == q["estado"])
                 and (not q["fecha"] or str(c["fecha"])[:10] == str(q["fecha"]))]
        start = (q["page"] - 1) * q["size"]
        return {"items": items[start:start + q["size"]], "page": q["page"], "size": q["size"], "total": len(items)}
    return jsonify(con_contingencia(desde_azure, desde_supabase))


@blp.route("/<int:cita_id>")
@requiere("PACIENTE", "MEDICO", "ADMIN")
def obtener(cita_id):
    """Detalle con médico asignado y ETag para control optimista."""
    return _con_etag(_cita(cita_id))


@blp.route("/<int:cita_id>/cancelar", methods=["POST"])
@blp.arguments(CancelarCitaSchema)
@requiere("PACIENTE", "MEDICO", "ADMIN")
def cancelar(d, cita_id):
    """Cancela una consulta propia y libera el horario; no modifica solicitudes ni pagos."""
    _cita(cita_id)
    azure.sp("agenda.sp_cancelar_cita", cita_id=cita_id, motivo=d["motivo"], row_ver=if_match(),
             medico_id=_medico_propio())
    return _con_etag(_cita(cita_id))


@blp.route("/<int:cita_id>/estado", methods=["PATCH"])
@blp.arguments(EstadoCitaSchema)
@requiere("MEDICO")
def cambiar_estado(d, cita_id):
    """Solo el médico asignado inicia/finaliza la consulta o registra inasistencia. Requiere If-Match."""
    if not tiene_rol("MEDICO"):
        raise ApiError(403, "La atención debe registrarla el médico asignado.", "PROHIBIDO")
    mid = medico_id()
    version = if_match(True)
    c = _cita(cita_id)
    if c["medico_id"] != mid:
        raise ApiError(404, "Consulta no encontrada.", "NO_ENCONTRADO")
    azure.sp("agenda.sp_actualizar_estado_cita", cita_id=cita_id, estado_nuevo=d["estado"],
             row_ver=version, medico_id=mid)
    return _con_etag(_cita(cita_id))


@blp.route("/<int:cita_id>/medico", methods=["PUT"])
@blp.arguments(AsignarMedicoSchema)
@requiere("ADMIN")
def asignar_medico(d, cita_id):
    """Asigna/reasigna consultas pendientes sin alterar fecha, paciente ni pagos. Requiere If-Match."""
    azure.sp("agenda.sp_asignar_medico_cita", cita_id=cita_id, medico_id=d["medico_id"], row_ver=if_match(True))
    return _con_etag(_cita(cita_id))
