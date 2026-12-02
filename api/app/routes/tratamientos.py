"""Servicio de tratamientos: prescripción y seguimiento por el médico tratante."""
from flask import g, jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..errors import ApiError, AzureNoDisponible
from ..schemas import SeguimientoSchema, TratamientoEdicionSchema, TratamientoSchema, TratamientosQuery
from ..security import (es_solo_paciente, etag, if_match, medico_id, paciente_id, requiere,
                        verificar_pertenencia)
from ..util import a_json, filtros, pagina

blp = Blueprint("tratamientos", __name__, url_prefix="/api/tratamientos", description="Servicio de tratamientos")


def _tratamiento(tratamiento_id: int) -> dict:
    """Tratamiento con indicaciones y seguimientos. Incluye row_ver (lo retira _respuesta y lo envía como ETag)."""
    t = azure.uno("SELECT t.*, tr.descripcion, tr.solicitud_id, tr.row_ver FROM clinica.vw_tratamientos_paciente t "
                  "JOIN clinica.tratamientos tr ON tr.id = t.tratamiento_id WHERE t.tratamiento_id = ?", tratamiento_id)
    if not t:
        raise ApiError(404, "Tratamiento no encontrado.", "NO_ENCONTRADO")
    verificar_pertenencia(t["paciente_id"])
    t["indicaciones"] = azure.consulta("SELECT id, medicamento, dosis, frecuencia, duracion_dias, via, indicaciones "
                                       "FROM clinica.tratamiento_indicaciones WHERE tratamiento_id = ? ORDER BY id",
                                       tratamiento_id)
    t["seguimientos"] = azure.consulta("SELECT s.id, s.fecha, s.nota, s.evolucion, CONCAT(m.nombres, ' ', m.apellidos) "
                                       "AS medico FROM clinica.seguimientos_tratamiento s JOIN clinica.medicos m "
                                       "ON m.id = s.medico_id WHERE s.tratamiento_id = ? ORDER BY s.fecha",
                                       tratamiento_id)
    # Solo el médico que lo registró puede editarlo, eliminarlo o registrar controles (y solo mientras está activo).
    # Los demás médicos solo lo consultan.
    propio = t["estado"] == "ACTIVO" and not es_solo_paciente() and g.claims.get("medico_id") == t["medico_id"]
    t["puede_editar"] = propio
    t["puede_seguimiento"] = propio
    t["puede_eliminar"] = propio and not t["seguimientos"]
    return t


def _respuesta(t: dict, status: int = 200, ubicacion: str | None = None):
    rv = t.pop("row_ver", None)
    resp = jsonify(t)
    resp.status_code = status
    if rv:
        resp.headers["ETag"] = etag(rv)
    if ubicacion:
        resp.headers["Location"] = ubicacion
    return resp


def _indicaciones_json(indicaciones: list) -> str | None:
    return a_json(indicaciones) if indicaciones else None


@blp.route("", methods=["POST"])
@blp.arguments(TratamientoSchema)
@requiere("MEDICO")
def crear(d):
    """Registra un tratamiento con sus indicaciones (transacción única en BD) y notifica al paciente."""
    r = azure.sp("clinica.sp_registrar_tratamiento", paciente_id=d["paciente_id"], medico_id=medico_id(),
                 diagnostico=d["diagnostico"], solicitud_id=d["solicitud_id"], cie10=d["cie10"],
                 descripcion=d["descripcion"], fecha_inicio=d["fecha_inicio"], fecha_fin=d["fecha_fin"],
                 indicaciones_json=_indicaciones_json(d["indicaciones"]))[0]
    return _respuesta(_tratamiento(r["tratamiento_id"]), 201, f"/api/tratamientos/{r['tratamiento_id']}")


@blp.route("")
@blp.arguments(TratamientosQuery, location="query")
@requiere()
def listar(q):
    """Tratamientos propios (paciente, con contingencia) o todos (personal)."""
    pid = paciente_id() if es_solo_paciente() else q["paciente_id"]
    cond, params = filtros([("paciente_id = ?", pid), ("estado = ?", q["estado"])])
    try:
        return jsonify(pagina("SELECT * FROM clinica.vw_tratamientos_paciente WHERE 1=1" + cond, params,
                              "fecha_inicio DESC, tratamiento_id DESC", q["page"], q["size"]))
    except AzureNoDisponible:
        if not pid:
            raise
        g.origen_datos = "supabase"
        items = contingencia.tratamientos_paciente(pid)
        return jsonify({"items": items, "page": 1, "size": len(items), "total": len(items)})


@blp.route("/<int:tratamiento_id>")
@requiere()
def obtener(tratamiento_id):
    """Detalle del tratamiento. Devuelve ETag para editarlo o eliminarlo con If-Match."""
    return _respuesta(_tratamiento(tratamiento_id))


@blp.route("/<int:tratamiento_id>", methods=["PUT"])
@blp.arguments(TratamientoEdicionSchema)
@requiere("MEDICO")
def editar(d, tratamiento_id):
    """Edita un tratamiento activo (solo el médico que lo registró). Reemplaza diagnóstico, CIE-10, plan,
    fecha de fin y la lista completa de medicamentos. Exige If-Match; si cambió, responde 409."""
    rv = if_match(True)
    azure.sp("clinica.sp_actualizar_tratamiento", tratamiento_id=tratamiento_id, medico_id=medico_id(), row_ver=rv,
             diagnostico=d["diagnostico"], cie10=d["cie10"], descripcion=d["descripcion"], fecha_fin=d["fecha_fin"],
             indicaciones_json=_indicaciones_json(d["indicaciones"]))
    return _respuesta(_tratamiento(tratamiento_id))


@blp.route("/<int:tratamiento_id>", methods=["DELETE"])
@requiere("MEDICO")
def eliminar(tratamiento_id):
    """Elimina un tratamiento registrado por error: solo el médico que lo registró, activo y sin controles de
    seguimiento. Exige If-Match. Queda en la auditoría y se elimina también de la réplica de contingencia."""
    rv = if_match(True)
    azure.sp("clinica.sp_eliminar_tratamiento", tratamiento_id=tratamiento_id, medico_id=medico_id(), row_ver=rv)
    return "", 204


@blp.route("/<int:tratamiento_id>/seguimientos", methods=["POST"])
@blp.arguments(SeguimientoSchema)
@requiere("MEDICO")
def seguimiento(d, tratamiento_id):
    """Registra un control de seguimiento (solo el médico que registró el tratamiento); ALTA lo finaliza."""
    autor = azure.uno("SELECT medico_id FROM clinica.tratamientos WHERE id = ?", tratamiento_id)
    if not autor:
        raise ApiError(404, "Tratamiento no encontrado.", "NO_ENCONTRADO")
    if autor["medico_id"] != medico_id():
        raise ApiError(403, "Solo el médico que registró el tratamiento puede registrar controles de seguimiento.",
                       "NO_ES_MEDICO_TRATANTE")
    azure.sp("clinica.sp_registrar_seguimiento", tratamiento_id=tratamiento_id, medico_id=medico_id(),
             nota=d["nota"], evolucion=d["evolucion"], nuevo_estado=d["nuevo_estado"])
    return _respuesta(_tratamiento(tratamiento_id), 201)
