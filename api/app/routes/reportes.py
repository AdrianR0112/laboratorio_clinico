"""Reportes administrativos y operativos (sistema transaccional Angular).

GET /api/reportes                      -> reportes disponibles para el rol del usuario
GET /api/reportes/<clave>?desde&hasta&formato=json|csv|pdf

Cada descarga CSV/PDF queda registrada en laboratorio.reportes_pdf (tipo ADMINISTRATIVO) con su hash SHA-256.
"""
import csv
import hashlib
import io
from datetime import date, timedelta

from flask import Response, g, jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError
from ..schemas import ReporteQuery
from ..security import requiere, tiene_rol
from ..services.pdf import informe_tabla

blp = Blueprint("reportes", __name__, url_prefix="/api/reportes",
                description="Reportes de ingresos, producción, exámenes, resultados fuera de rango y citas")

# clave -> definición. Fechas: [desde, hasta + 1 día)
REPORTES = {
    "ingresos": {
        "titulo": "Ingresos por día y método de pago",
        "roles": ("ADMIN",),
        "columnas": [("fecha", "Fecha"), ("metodo", "Método"), ("pagos", "Pagos"), ("total", "Total USD")],
        "totales": ("pagos", "total"),
        "sql": "SELECT CAST(fecha_confirmacion AS DATE) AS fecha, metodo_nombre AS metodo, COUNT(*) AS pagos, "
               "SUM(monto) AS total FROM pagos.vw_pagos_resumen WHERE estado = 'APROBADO' "
               "AND fecha_confirmacion >= ? AND fecha_confirmacion < ? "
               "GROUP BY CAST(fecha_confirmacion AS DATE), metodo_nombre ORDER BY fecha, metodo",
    },
    "produccion-laboratorio": {
        "titulo": "Producción del laboratorio por laboratorista",
        "roles": ("ADMIN", "LABORATORISTA"),
        "columnas": [("laboratorista", "Laboratorista"), ("resultados", "Resultados"), ("publicados", "Publicados"),
                     ("borradores", "Borradores"), ("corregidos", "Corregidos"),
                     ("fuera_rango", "Con valores fuera de rango"), ("horas_promedio", "Horas promedio muestra→validación")],
        "totales": ("resultados", "publicados", "borradores", "corregidos", "fuera_rango"),
        "sql": "SELECT CONCAT(l.nombres, N' ', l.apellidos) AS laboratorista, COUNT(*) AS resultados, "
               "SUM(CASE WHEN r.estado IN ('PUBLICADO','CORREGIDO') THEN 1 ELSE 0 END) AS publicados, "
               "SUM(CASE WHEN r.estado = 'BORRADOR' THEN 1 ELSE 0 END) AS borradores, "
               "SUM(CASE WHEN r.version > 1 THEN 1 ELSE 0 END) AS corregidos, "
               "SUM(fr.alterado) AS fuera_rango, "
               "CAST(AVG(CAST(DATEDIFF(MINUTE, d.fecha_toma_muestra, r.fecha_validacion) AS DECIMAL(12,2))) / 60 "
               "AS DECIMAL(10,1)) AS horas_promedio "
               "FROM laboratorio.resultados r JOIN clinica.laboratoristas l ON l.id = r.laboratorista_id "
               "JOIN laboratorio.solicitud_detalle d ON d.id = r.detalle_id "
               "OUTER APPLY (SELECT MAX(CAST(v.fuera_rango AS INT)) AS alterado FROM laboratorio.resultado_valores v "
               "WHERE v.resultado_id = r.id) fr "
               "WHERE r.fecha_resultado >= ? AND r.fecha_resultado < ? "
               "GROUP BY l.nombres, l.apellidos ORDER BY resultados DESC",
    },
    "examenes-mas-solicitados": {
        "titulo": "Exámenes más solicitados",
        "roles": ("ADMIN", "LABORATORISTA", "MEDICO"),
        "columnas": [("codigo", "Código"), ("examen", "Examen"), ("categoria", "Categoría"),
                     ("solicitudes", "Veces solicitado"), ("monto", "Monto USD")],
        "totales": ("solicitudes", "monto"),
        "sql": "SELECT te.codigo, te.nombre AS examen, ce.nombre AS categoria, COUNT(*) AS solicitudes, "
               "SUM(d.precio_unitario) AS monto FROM laboratorio.solicitud_detalle d "
               "JOIN laboratorio.solicitudes_examen s ON s.id = d.solicitud_id "
               "JOIN laboratorio.tipos_examen te ON te.id = d.tipo_examen_id "
               "JOIN laboratorio.categorias_examen ce ON ce.id = te.categoria_id "
               "WHERE s.estado <> 'ANULADA' AND s.created_at >= ? AND s.created_at < ? "
               "GROUP BY te.codigo, te.nombre, ce.nombre ORDER BY solicitudes DESC, examen",
    },
    "resultados-fuera-de-rango": {
        "titulo": "Resultados publicados con valores fuera de rango",
        "roles": ("ADMIN", "LABORATORISTA", "MEDICO"),
        "columnas": [("fecha_validacion", "Validado"), ("solicitud_codigo", "Solicitud"), ("paciente", "Paciente"),
                     ("cedula", "Cédula"), ("examen", "Examen"), ("parametro", "Parámetro"), ("valor", "Valor"),
                     ("unidad", "Unidad"), ("referencia", "Referencia")],
        "totales": (),
        "sql": "SELECT fecha_validacion, solicitud_codigo, paciente, cedula, examen, parametro, "
               "COALESCE(CAST(CAST(valor_numerico AS FLOAT) AS NVARCHAR(30)), valor_texto) AS valor, unidad, "
               "CASE WHEN valor_min IS NULL AND valor_max IS NULL THEN referencia_texto ELSE "
               "CONCAT(CAST(CAST(valor_min AS FLOAT) AS NVARCHAR(30)), N' – ', CAST(CAST(valor_max AS FLOAT) AS NVARCHAR(30))) "
               "END AS referencia FROM laboratorio.vw_resultados_paciente "
               "WHERE fuera_rango = 1 AND fecha_validacion >= ? AND fecha_validacion < ? "
               "ORDER BY fecha_validacion DESC, solicitud_codigo",
    },
    "citas": {
        "titulo": "Citas por día y estado",
        "roles": ("ADMIN", "LABORATORISTA"),
        "columnas": [("fecha", "Fecha"), ("total", "Total"), ("reservadas", "Reservadas"),
                     ("confirmadas", "Confirmadas"), ("atendidas", "Atendidas"), ("canceladas", "Canceladas"),
                     ("no_asistio", "No asistió")],
        "totales": ("total", "reservadas", "confirmadas", "atendidas", "canceladas", "no_asistio"),
        "sql": "SELECT f.fecha, COUNT(*) AS total, "
               "SUM(CASE WHEN c.estado = 'RESERVADA' THEN 1 ELSE 0 END) AS reservadas, "
               "SUM(CASE WHEN c.estado = 'CONFIRMADA' THEN 1 ELSE 0 END) AS confirmadas, "
               "SUM(CASE WHEN c.estado = 'ATENDIDA' THEN 1 ELSE 0 END) AS atendidas, "
               "SUM(CASE WHEN c.estado = 'CANCELADA' THEN 1 ELSE 0 END) AS canceladas, "
               "SUM(CASE WHEN c.estado = 'NO_ASISTIO' THEN 1 ELSE 0 END) AS no_asistio "
               "FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id = c.franja_id "
               "WHERE f.fecha >= ? AND f.fecha < ? GROUP BY f.fecha ORDER BY f.fecha",
    },
}


def _permitido(defn) -> bool:
    return tiene_rol(*defn["roles"]) or tiene_rol("ADMIN")


@blp.route("")
@requiere("ADMIN", "LABORATORISTA", "MEDICO")
def disponibles():
    """Reportes que puede generar el usuario según su rol."""
    return jsonify([{"clave": k, "titulo": v["titulo"], "columnas": [{"campo": c, "titulo": t} for c, t in v["columnas"]]}
                    for k, v in REPORTES.items() if _permitido(v)])


def _texto(v) -> str:
    if v is None:
        return ""
    if hasattr(v, "isoformat"):
        return v.isoformat(sep=" ") if hasattr(v, "hour") else v.isoformat()
    return str(v)


@blp.route("/<clave>")
@blp.arguments(ReporteQuery, location="query")
@requiere("ADMIN", "LABORATORISTA", "MEDICO")
def generar(q, clave):
    """Genera un reporte para el rango de fechas (por defecto, últimos 30 días) en JSON, CSV o PDF."""
    defn = REPORTES.get(clave)
    if not defn:
        raise ApiError(404, "Reporte no encontrado.", "NO_ENCONTRADO")
    if not _permitido(defn):
        raise ApiError(403, "Su rol no puede generar este reporte.", "PROHIBIDO")
    hasta = q["hasta"] or date.today()
    desde = q["desde"] or hasta - timedelta(days=30)
    if (hasta - desde).days > 366:
        raise ApiError(422, "El rango máximo es de un año.", "RANGO_INVALIDO")
    filas = azure.consulta(defn["sql"], desde, hasta + timedelta(days=1))
    totales = {c: sum((f.get(c) or 0) for f in filas) for c in defn["totales"]}
    cuerpo = {"reporte": clave, "titulo": defn["titulo"], "desde": desde, "hasta": hasta,
              "columnas": [{"campo": c, "titulo": t} for c, t in defn["columnas"]],
              "filas": filas, "totales": totales, "total_filas": len(filas)}
    if q["formato"] == "json":
        return jsonify(cuerpo)

    nombre = f"reporte_{clave}_{desde:%Y%m%d}_{hasta:%Y%m%d}.{q['formato']}"
    if q["formato"] == "csv":
        buf = io.StringIO()
        w = csv.writer(buf, delimiter=";")
        w.writerow([t for _, t in defn["columnas"]])
        for f in filas:
            w.writerow([_texto(f.get(c)) for c, _ in defn["columnas"]])
        if totales:
            w.writerow(["TOTAL" if i == 0 else _texto(totales.get(c, "")) for i, (c, _) in enumerate(defn["columnas"])])
        contenido = ("﻿" + buf.getvalue()).encode("utf-8")  # BOM para Excel
        mime = "text/csv; charset=utf-8"
    else:
        lab = azure.uno("SELECT TOP (1) nombre, direccion, telefono, email FROM laboratorio.info_laboratorio ORDER BY id") or {}
        contenido = informe_tabla(lab, defn["titulo"], f"Periodo: {desde:%d/%m/%Y} – {hasta:%d/%m/%Y}",
                                  [(c, t) for c, t in defn["columnas"]], filas, totales,
                                  generado_por=g.claims.get("nombre") or g.claims.get("email"))
        mime = "application/pdf"
    sha = hashlib.sha256(contenido).hexdigest()
    azure.sp("laboratorio.sp_registrar_reporte_pdf", tipo="ADMINISTRATIVO", generado_por=g.usuario_id,
             solicitud_id=None, resultado_id=None, accion="DESCARGADO", ruta_archivo=f"reportes/{nombre}",
             hash_sha256=sha)
    return Response(contenido, mimetype=mime,
                    headers={"Content-Disposition": f'attachment; filename="{nombre}"', "X-Content-SHA256": sha})
