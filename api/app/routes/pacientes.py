"""Consulta de pacientes para el personal clínico (médico y laboratorista)."""
from flask import jsonify, request
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import PaginacionQuery
from ..security import requiere
from ..util import pagina

blp = Blueprint("pacientes", __name__, url_prefix="/api/pacientes", description="Pacientes (personal clínico)")

_CAMPOS = ("id, cedula, nombres, apellidos, CONCAT(nombres, ' ', apellidos) AS nombre_completo, fecha_nacimiento, "
           "sexo, telefono, email, tipo_sangre, alergias, activo")


@blp.route("")
@blp.arguments(PaginacionQuery, location="query")
@blp.doc(parameters=[{"in": "query", "name": "buscar", "schema": {"type": "string"},
                      "description": "Cédula o parte del nombre/apellido"}])
@requiere("MEDICO", "LABORATORISTA")
def listar(q):
    buscar = (request.args.get("buscar") or "").strip()[:80]
    base = f"SELECT {_CAMPOS} FROM clinica.pacientes WHERE activo = 1"
    params = []
    if buscar:
        base += " AND (cedula LIKE ? OR CONCAT(nombres, ' ', apellidos) LIKE ?)"
        params = [f"{buscar}%", f"%{buscar}%"]
    return jsonify(pagina(base, params, "apellidos, nombres", q["page"], q["size"]))


@blp.route("/<int:paciente_id>")
@requiere("MEDICO", "LABORATORISTA")
def obtener(paciente_id):
    p = azure.uno(f"SELECT {_CAMPOS}, direccion, contacto_emergencia FROM clinica.pacientes WHERE id = ?", paciente_id)
    if not p:
        raise ApiError(404, "Paciente no encontrado.", "NO_ENCONTRADO")
    return jsonify(p)
