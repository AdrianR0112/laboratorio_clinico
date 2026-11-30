"""Servicio de citas: disponibilidad, reserva con control de concurrencia, cancelación y estados."""
from datetime import date, timedelta

from flask import g, jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..db.concurrencia import transaccion
from ..errors import ApiError
from ..schemas import (CancelarCitaSchema, CitasQuery, EstadoCitaSchema, FranjasQuery, GenerarFranjasSchema,
                       ReservaSchema)
from ..security import es_solo_paciente, etag, if_match, paciente_id, requiere, verificar_pertenencia
from ..util import con_contingencia, creado, filtros, pagina

blp = Blueprint("citas", __name__, url_prefix="/api/citas", description="Servicio de citas")

_SQL_CITA = ("SELECT v.cita_id, v.codigo, v.estado, v.motivo, v.canal, v.created_at, v.franja_id, v.fecha, "
             "v.hora_inicio, v.hora_fin, v.paciente_id, v.cedula, v.paciente, v.cancelada_en, v.motivo_cancelacion, "
             "c.row_ver FROM agenda.vw_citas_detalle v JOIN agenda.citas c ON c.id = v.cita_id")


def _cita(cita_id: int) -> dict:
    c = azure.uno(_SQL_CITA + " WHERE v.cita_id = ?", cita_id)
    if not c:
        raise ApiError(404, "Cita no encontrada.", "NO_ENCONTRADO")
    verificar_pertenencia(c["paciente_id"])
    return c


def _con_etag(c: dict, status: int = 200):
    rv = c.pop("row_ver", None)
    resp = jsonify(c)
    resp.status_code = status
    if rv:
        resp.headers["ETag"] = etag(rv)
    return resp


@blp.route("/franjas")
@blp.arguments(FranjasQuery, location="query")
@blp.doc(security=[])
def franjas(q):
    """Franjas horarias con cupo disponible (público). Por defecto: hoy + 14 días."""
    desde = q["desde"] or date.today()
    hasta = q["hasta"] or desde + timedelta(days=14)
    filas = azure.consulta("SELECT franja_id, fecha, hora_inicio, hora_fin, capacidad, ocupados, cupos_libres "
                           "FROM agenda.vw_franjas_disponibles WHERE fecha BETWEEN ? AND ? ORDER BY fecha, hora_inicio",
                           desde, hasta)
    return jsonify({"desde": desde, "hasta": hasta, "franjas": filas})


@blp.route("/franjas/generar", methods=["POST"])
@blp.arguments(GenerarFranjasSchema)
@requiere("ADMIN")
def generar_franjas(d):
    """Genera franjas a partir de los horarios de atención (idempotente)."""
    with transaccion("admin:generar-franjas") as db:
        return jsonify(db.sp("agenda.sp_generar_franjas", desde=d["desde"], hasta=d["hasta"])[0])


@blp.route("", methods=["POST"])
@blp.arguments(ReservaSchema)
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def reservar(d):
    """Reserva una cita. Control de concurrencia en BD (UPDLOCK/HOLDLOCK + CHECK de cupo).
    Si dos pacientes reservan el último cupo a la vez, uno recibe 409 (50010)."""
    if es_solo_paciente():
        pid, canal = paciente_id(), "WEB_FLUTTER"
        if d["paciente_id"] and d["paciente_id"] != pid:
            raise ApiError(403, "Un paciente solo puede reservar para sí mismo.", "PROHIBIDO")
    else:
        if not d["paciente_id"]:
            raise ApiError(422, "Indique paciente_id para reservar en nombre de un paciente.", "VALIDACION")
        pid, canal = d["paciente_id"], "ANGULAR"
    r = azure.sp("agenda.sp_reservar_cita", paciente_id=pid, franja_id=d["franja_id"], motivo=d["motivo"], canal=canal)[0]
    return _con_etag(_cita(r["cita_id"]), 201)


@blp.route("")
@blp.arguments(CitasQuery, location="query")
@requiere()
def listar(q):
    """Citas propias (paciente) o todas (personal), con filtros."""
    pid = paciente_id() if es_solo_paciente() else q["paciente_id"]

    def desde_azure():
        cond, params = filtros([("v.paciente_id = ?", pid), ("v.estado = ?", q["estado"]), ("v.fecha = ?", q["fecha"])])
        base = ("SELECT v.cita_id, v.codigo, v.estado, v.motivo, v.canal, v.fecha, v.hora_inicio, v.hora_fin, "
                "v.paciente_id, v.cedula, v.paciente FROM agenda.vw_citas_detalle v WHERE 1=1" + cond)
        return pagina(base, params, "v.fecha DESC, v.hora_inicio DESC", q["page"], q["size"])

    def desde_supabase():
        if not pid:
            raise ApiError(503, "En modo contingencia solo se consultan las citas de un paciente.", "MODO_CONTINGENCIA")
        items = contingencia.citas_paciente(pid)
        return {"items": items, "page": 1, "size": len(items), "total": len(items)}

    return jsonify(con_contingencia(desde_azure, desde_supabase))


@blp.route("/<int:cita_id>")
@requiere()
def obtener(cita_id):
    """Detalle de una cita. Devuelve ETag para control optimista."""
    return _con_etag(_cita(cita_id))


@blp.route("/<int:cita_id>/cancelar", methods=["POST"])
@blp.arguments(CancelarCitaSchema)
@requiere("PACIENTE", "LABORATORISTA", "ADMIN")
def cancelar(d, cita_id):
    """Cancela una cita y libera el cupo. Enviar If-Match con el ETag para control optimista."""
    _cita(cita_id)  # valida existencia y pertenencia
    azure.sp("agenda.sp_cancelar_cita", cita_id=cita_id, motivo=d["motivo"], row_ver=if_match())
    return _con_etag(_cita(cita_id))


@blp.route("/<int:cita_id>/estado", methods=["PATCH"])
@blp.arguments(EstadoCitaSchema)
@requiere("LABORATORISTA", "ADMIN")
def cambiar_estado(d, cita_id):
    """Cambia el estado (CONFIRMADA, ATENDIDA, NO_ASISTIO). Requiere If-Match (control optimista)."""
    azure.sp("agenda.sp_actualizar_estado_cita", cita_id=cita_id, estado_nuevo=d["estado"], row_ver=if_match(True))
    return _con_etag(_cita(cita_id))
