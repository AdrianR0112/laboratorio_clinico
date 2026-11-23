"""Información pública del laboratorio y catálogo de exámenes (portal Flutter, sin autenticación)."""
from flask import jsonify, request
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..errors import ApiError
from ..util import con_contingencia

blp = Blueprint("publico", __name__, url_prefix="/api/publico", description="Información pública (con contingencia)")


@blp.route("/laboratorio")
@blp.doc(security=[])
def laboratorio():
    """Datos del laboratorio: dirección, horario, contacto."""
    info = con_contingencia(
        lambda: azure.uno("SELECT TOP (1) id, nombre, ruc, direccion, telefono, email, horario_texto, descripcion, "
                          "sitio_web FROM laboratorio.info_laboratorio ORDER BY id"),
        contingencia.info_laboratorio)
    if info is not None:
        info["horarios"] = con_contingencia(
            lambda: azure.consulta("SELECT dia_semana, hora_inicio, hora_fin FROM agenda.horarios_atencion "
                                   "WHERE activo = 1 ORDER BY dia_semana, hora_inicio"),
            lambda: [])
    return jsonify(info or {})


@blp.route("/examenes")
@blp.doc(security=[], parameters=[{"in": "query", "name": "categoria", "schema": {"type": "string"}},
                                  {"in": "query", "name": "buscar", "schema": {"type": "string"}}])
def examenes():
    """Catálogo de exámenes activos con precio y preparación."""
    categoria = request.args.get("categoria")
    buscar = (request.args.get("buscar") or "")[:80]

    def desde_azure():
        sql = ("SELECT t.id, t.codigo, t.nombre, c.nombre AS categoria, t.descripcion, t.precio, t.tipo_muestra, "
               "t.requiere_ayuno, t.preparacion, t.tiempo_entrega_horas FROM laboratorio.tipos_examen t "
               "JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id WHERE t.activo = 1")
        params = []
        if categoria:
            sql += " AND c.nombre = ?"
            params.append(categoria)
        if buscar:
            sql += " AND (t.nombre LIKE ? OR t.codigo LIKE ?)"
            params += [f"%{buscar}%", f"%{buscar}%"]
        return azure.consulta(sql + " ORDER BY c.nombre, t.nombre", *params)

    return jsonify(con_contingencia(desde_azure, lambda: contingencia.examenes(categoria)))


@blp.route("/examenes/<int:examen_id>")
@blp.doc(security=[])
def examen(examen_id):
    """Detalle de un examen con sus parámetros y rangos de referencia."""
    def desde_azure():
        e = azure.uno("SELECT t.id, t.codigo, t.nombre, c.nombre AS categoria, t.descripcion, t.precio, t.tipo_muestra, "
                      "t.requiere_ayuno, t.preparacion, t.tiempo_entrega_horas FROM laboratorio.tipos_examen t "
                      "JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id WHERE t.id = ? AND t.activo = 1",
                      examen_id)
        if e:
            e["parametros"] = azure.consulta("SELECT id, nombre, unidad, valor_min, valor_max, referencia_texto, orden "
                                             "FROM laboratorio.parametros_examen WHERE tipo_examen_id = ? ORDER BY orden",
                                             examen_id)
        return e

    def desde_supabase():
        return next((x for x in contingencia.examenes() if x["id"] == examen_id), None)

    e = con_contingencia(desde_azure, desde_supabase)
    if not e:
        raise ApiError(404, "Examen no encontrado.", "NO_ENCONTRADO")
    return jsonify(e)


@blp.route("/categorias")
@blp.doc(security=[])
def categorias():
    return jsonify(con_contingencia(
        lambda: azure.consulta("SELECT id, nombre, descripcion FROM laboratorio.categorias_examen ORDER BY nombre"),
        lambda: sorted({x["categoria"] for x in contingencia.examenes()})))
