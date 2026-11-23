"""Servicio de tratamientos: prescripción y seguimiento por el médico tratante."""
from flask import g, jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..errors import ApiError, AzureNoDisponible
from ..schemas import SeguimientoSchema, TratamientoSchema, TratamientosQuery
from ..security import es_solo_paciente, medico_id, paciente_id, requiere, verificar_pertenencia
from ..util import a_json, creado, filtros, pagina

blp = Blueprint("tratamientos", __name__, url_prefix="/api/tratamientos", description="Servicio de tratamientos")


def _tratamiento(tratamiento_id: int) -> dict:
    t = azure.uno("SELECT t.*, tr.descripcion, tr.solicitud_id FROM clinica.vw_tratamientos_paciente t "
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
    return t


@blp.route("", methods=["POST"])
@blp.arguments(TratamientoSchema)
@requiere("MEDICO")
def crear(d):
    """Registra un tratamiento con sus indicaciones (transacción única en BD) y notifica al paciente."""
    r = azure.sp("clinica.sp_registrar_tratamiento", paciente_id=d["paciente_id"], medico_id=medico_id(),
                 diagnostico=d["diagnostico"], solicitud_id=d["solicitud_id"], cie10=d["cie10"],
                 descripcion=d["descripcion"], fecha_inicio=d["fecha_inicio"], fecha_fin=d["fecha_fin"],
                 indicaciones_json=a_json(d["indicaciones"]) if d["indicaciones"] else None)[0]
    return creado(_tratamiento(r["tratamiento_id"]), f"/api/tratamientos/{r['tratamiento_id']}")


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
    return jsonify(_tratamiento(tratamiento_id))


@blp.route("/<int:tratamiento_id>/seguimientos", methods=["POST"])
@blp.arguments(SeguimientoSchema)
@requiere("MEDICO")
def seguimiento(d, tratamiento_id):
    """Registra un control de seguimiento; evolución ALTA finaliza el tratamiento."""
    azure.sp("clinica.sp_registrar_seguimiento", tratamiento_id=tratamiento_id, medico_id=medico_id(),
             nota=d["nota"], evolucion=d["evolucion"], nuevo_estado=d["nuevo_estado"])
    return creado(_tratamiento(tratamiento_id))
