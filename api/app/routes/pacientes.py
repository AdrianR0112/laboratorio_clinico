"""Consulta de pacientes para el personal clínico (médico y laboratorista)."""
from flask import jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import PacientesQuery
from ..security import requiere
from ..util import filtros, pagina

blp = Blueprint("pacientes", __name__, url_prefix="/api/pacientes", description="Pacientes (personal clínico)")

_CAMPOS = ("id, cedula, nombres, apellidos, CONCAT(nombres, ' ', apellidos) AS nombre_completo, fecha_nacimiento, "
           "sexo, telefono, email, tipo_sangre, alergias, activo")


@blp.route("")
@blp.arguments(PacientesQuery, location="query")
@requiere("MEDICO", "LABORATORISTA")
def listar(q):
    """Pacientes activos. Filtros: buscar (cédula o nombre), sexo, tipo_sangre, edad (MENOR < 18, ADULTO 18-64,
    MAYOR >= 65) y orden (APELLIDO o RECIENTES)."""
    hoy = "CAST(SYSDATETIME() AS DATE)"
    edades = {"MENOR": f"fecha_nacimiento > DATEADD(YEAR, -18, {hoy})",
              "ADULTO": f"fecha_nacimiento <= DATEADD(YEAR, -18, {hoy}) AND fecha_nacimiento > DATEADD(YEAR, -65, {hoy})",
              "MAYOR": f"fecha_nacimiento <= DATEADD(YEAR, -65, {hoy})"}
    cond, params = filtros([("sexo = ?", q["sexo"]), ("tipo_sangre = ?", q["tipo_sangre"])])
    if q["edad"]:
        cond += " AND " + edades[q["edad"]]
    if q["buscar"]:
        cond += " AND (cedula LIKE ? OR CONCAT(nombres, ' ', apellidos) LIKE ?)"
        params += [f"{q['buscar']}%", f"%{q['buscar']}%"]
    orden = "id DESC" if q["orden"] == "RECIENTES" else "apellidos, nombres"
    return jsonify(pagina(f"SELECT {_CAMPOS} FROM clinica.pacientes WHERE activo = 1" + cond, params,
                          orden, q["page"], q["size"]))


@blp.route("/<int:paciente_id>")
@requiere("MEDICO", "LABORATORISTA")
def obtener(paciente_id):
    p = azure.uno(f"SELECT {_CAMPOS}, direccion, contacto_emergencia FROM clinica.pacientes WHERE id = ?", paciente_id)
    if not p:
        raise ApiError(404, "Paciente no encontrado.", "NO_ENCONTRADO")
    return jsonify(p)
