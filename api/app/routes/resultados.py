"""Servicio de resultados: registro, validación/publicación, consulta (con contingencia) y PDF."""
from flask import Response, g, jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..errors import ApiError, AzureNoDisponible
from ..schemas import ObservacionSchema, ResultadoSchema, ResultadosQuery
from ..security import es_solo_paciente, etag, if_match, laboratorista_id, medico_id, paciente_id, requiere, verificar_pertenencia
from ..services.pdf import informe_resultado
from ..util import a_json, creado, filtros, pagina

blp = Blueprint("resultados", __name__, url_prefix="/api/resultados", description="Servicio de resultados")

_SQL = ("SELECT r.id AS resultado_id, r.estado, r.conclusion, r.fecha_resultado, r.fecha_validacion, r.version, "
        "r.row_ver, d.id AS detalle_id, d.codigo_muestra, d.fecha_toma_muestra, s.id AS solicitud_id, "
        "s.codigo AS solicitud_codigo, p.id AS paciente_id, p.cedula, CONCAT(p.nombres, ' ', p.apellidos) AS paciente, "
        "p.fecha_nacimiento, p.sexo, t.id AS tipo_examen_id, t.codigo AS examen_codigo, t.nombre AS examen, "
        "c.nombre AS categoria, CONCAT(l.nombres, ' ', l.apellidos) AS laboratorista, "
        "CASE WHEN lv.id IS NOT NULL THEN CONCAT(lv.nombres, ' ', lv.apellidos) END AS validado_por, "
        "CASE WHEN m.id IS NOT NULL THEN CONCAT(m.nombres, ' ', m.apellidos) END AS medico_solicitante "
        "FROM laboratorio.resultados r "
        "JOIN laboratorio.solicitud_detalle d ON d.id = r.detalle_id "
        "JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id "
        "JOIN clinica.pacientes p ON p.id = s.paciente_id "
        "JOIN laboratorio.tipos_examen t ON t.id = d.tipo_examen_id "
        "JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id "
        "JOIN clinica.laboratoristas l ON l.id = r.laboratorista_id "
        "LEFT JOIN clinica.laboratoristas lv ON lv.id = r.validado_por "
        "LEFT JOIN clinica.medicos m ON m.id = s.medico_solicitante_id")


def _resultado_azure(resultado_id: int) -> dict:
    r = azure.uno(_SQL + " WHERE r.id = ?", resultado_id)
    if not r:
        raise ApiError(404, "Resultado no encontrado.", "NO_ENCONTRADO")
    verificar_pertenencia(r["paciente_id"])
    if es_solo_paciente() and r["estado"] not in ("PUBLICADO", "CORREGIDO"):
        raise ApiError(404, "Resultado no encontrado.", "NO_ENCONTRADO")
    r["valores"] = azure.consulta(
        "SELECT pe.id AS parametro_id, pe.nombre AS parametro, pe.unidad, rv.valor_numerico, rv.valor_texto, "
        "pe.valor_min, pe.valor_max, pe.referencia_texto, rv.fuera_rango FROM laboratorio.resultado_valores rv "
        "JOIN laboratorio.parametros_examen pe ON pe.id = rv.parametro_id WHERE rv.resultado_id = ? ORDER BY pe.orden",
        resultado_id)
    r["observaciones"] = azure.consulta(
        "SELECT o.id, o.observacion, o.created_at AS fecha, CONCAT(m.nombres, ' ', m.apellidos) AS medico "
        "FROM clinica.observaciones_medicas o JOIN clinica.medicos m ON m.id = o.medico_id "
        "WHERE o.resultado_id = ? ORDER BY o.created_at", resultado_id)
    return r


def _resultado_supabase(resultado_id: int) -> dict:
    r = contingencia.resultado(resultado_id)
    if not r:
        raise ApiError(404, "Resultado no encontrado (o aún no replicado).", "NO_ENCONTRADO")
    verificar_pertenencia(r["paciente_id"])
    return {"resultado_id": r["id_origen"], "estado": r["estado"], "conclusion": r["conclusion"],
            "fecha_resultado": r["fecha_resultado"], "fecha_validacion": r["fecha_validacion"],
            "version": r["version_resultado"], "codigo_muestra": r["codigo_muestra"],
            "fecha_toma_muestra": r["fecha_toma_muestra"], "solicitud_id": r["solicitud_id"],
            "solicitud_codigo": r["solicitud_codigo"], "paciente_id": r["paciente_id"], "cedula": r["paciente_cedula"],
            "paciente": r["paciente_nombre"], "examen_codigo": r["examen_codigo"], "examen": r["examen_nombre"],
            "categoria": r["categoria"], "laboratorista": r["laboratorista"],
            "medico_solicitante": r["medico_solicitante"], "valores": r["valores"],
            "observaciones": r["observaciones"], "sincronizado_en": r["sincronizado_en"]}


def obtener_resultado(resultado_id: int) -> dict:
    try:
        return _resultado_azure(resultado_id)
    except AzureNoDisponible:
        g.origen_datos = "supabase"
        return _resultado_supabase(resultado_id)


def _respuesta(r: dict, status: int = 200):
    rv = r.pop("row_ver", None)
    resp = jsonify(r)
    resp.status_code = status
    if rv:
        resp.headers["ETag"] = etag(rv)
    return resp


@blp.route("", methods=["POST"])
@blp.arguments(ResultadoSchema)
@requiere("LABORATORISTA")
def registrar(d):
    """Registra (o corrige con es_correccion=true) los valores de un examen. Queda en BORRADOR.
    Valida que los parámetros pertenezcan al examen y calcula 'fuera_rango'."""
    r = azure.sp("laboratorio.sp_registrar_resultado", detalle_id=d["detalle_id"], laboratorista_id=laboratorista_id(),
                 valores_json=a_json(d["valores"]), conclusion=d["conclusion"],
                 es_correccion=d["es_correccion"])[0]
    return _respuesta(_resultado_azure(r["resultado_id"]), 201)


@blp.route("/<int:resultado_id>/validar", methods=["POST"])
@requiere("LABORATORISTA")
def validar(resultado_id):
    """Valida y publica el resultado (If-Match obligatorio). Notifica al paciente y replica a Supabase/Mongo."""
    azure.sp("laboratorio.sp_validar_publicar_resultado", resultado_id=resultado_id,
             validado_por=laboratorista_id(), row_ver=if_match(True))
    return _respuesta(_resultado_azure(resultado_id))


@blp.route("")
@blp.arguments(ResultadosQuery, location="query")
@requiere()
def listar(q):
    """Resultados: el paciente ve solo los suyos publicados (con contingencia en Supabase)."""
    if es_solo_paciente():
        pid = paciente_id()
        try:
            cond, params = filtros([("p.id = ?", pid)])
            base = (_SQL.replace("r.row_ver, ", "") + " WHERE r.estado IN ('PUBLICADO','CORREGIDO')" + cond)
            return jsonify(pagina(base, params, "r.fecha_resultado DESC", q["page"], q["size"]))
        except AzureNoDisponible:
            g.origen_datos = "supabase"
            items = contingencia.resultados_paciente(pid)
            return jsonify({"items": items, "page": 1, "size": len(items), "total": len(items)})

    cond, params = filtros([("p.id = ?", q["paciente_id"]), ("r.estado = ?", q["estado"]),
                            ("t.categoria_id = ?", q["categoria_id"])])
    if q["buscar"]:
        cond += (" AND (CONCAT(p.nombres, ' ', p.apellidos) LIKE ? OR p.cedula LIKE ? "
                 "OR s.codigo LIKE ? OR t.nombre LIKE ?)")
        params += [f"%{q['buscar']}%"] * 4
    if q["fuera_rango"] is not None:
        cond += (" AND " + ("" if q["fuera_rango"] else "NOT ") +
                 "EXISTS (SELECT 1 FROM laboratorio.resultado_valores x WHERE x.resultado_id = r.id AND x.fuera_rango = 1)")
    base = _SQL.replace("r.row_ver, ", "") + " WHERE 1=1" + cond
    return jsonify(pagina(base, params, "r.fecha_resultado DESC", q["page"], q["size"]))


@blp.route("/<int:resultado_id>")
@requiere()
def obtener(resultado_id):
    """Resultado con valores, rangos y observaciones médicas. ETag para control optimista."""
    return _respuesta(obtener_resultado(resultado_id))


@blp.route("/<int:resultado_id>/pdf")
@requiere()
@blp.doc(responses={"200": {"description": "Informe PDF", "content": {"application/pdf": {}}}})
def pdf(resultado_id):
    """Descarga el informe del resultado en PDF (registra la descarga para trazabilidad)."""
    r = obtener_resultado(resultado_id)
    if r["estado"] not in ("PUBLICADO", "CORREGIDO") and es_solo_paciente():
        raise ApiError(404, "Resultado no encontrado.", "NO_ENCONTRADO")
    if g.origen_datos == "azure":
        lab = azure.uno("SELECT TOP (1) nombre, direccion, telefono, email FROM laboratorio.info_laboratorio") or {}
    else:
        lab = contingencia.info_laboratorio() or {}
    contenido, sha = informe_resultado(lab, r)
    if g.origen_datos == "azure":
        azure.sp("laboratorio.sp_registrar_reporte_pdf", tipo="RESULTADO", generado_por=g.usuario_id,
                 solicitud_id=r.get("solicitud_id"), resultado_id=resultado_id, accion="DESCARGADO",
                 ruta_archivo=None, hash_sha256=sha)
    nombre = f"resultado_{r.get('solicitud_codigo', '')}_{resultado_id}.pdf"
    return Response(contenido, mimetype="application/pdf",
                    headers={"Content-Disposition": f'attachment; filename="{nombre}"', "X-Content-SHA256": sha})


@blp.route("/<int:resultado_id>/observaciones", methods=["POST"])
@blp.arguments(ObservacionSchema)
@requiere("MEDICO")
def observar(d, resultado_id):
    """El médico tratante registra una observación sobre un resultado publicado."""
    r = azure.sp("clinica.sp_registrar_observacion", resultado_id=resultado_id, medico_id=medico_id(),
                 observacion=d["observacion"])[0]
    return creado({"observacion_id": r["observacion_id"], "resultado": obtener_resultado(resultado_id)})
