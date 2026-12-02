"""Monitoreo para el administrador: tablero, replicación, auditoría y logs."""
from flask import jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..db.disponibilidad import breaker
from ..schemas import AuditoriaQuery, LogsQuery, PaginacionQuery
from ..security import requiere
from ..util import filtros, pagina

blp = Blueprint("admin", __name__, url_prefix="/api/admin", description="Monitoreo y auditoría (ADMIN)")


@blp.route("/dashboard")
@requiere("ADMIN")
def dashboard():
    d = azure.uno("SELECT * FROM dbo.vw_dashboard_admin")
    d["ingresos_por_metodo"] = azure.consulta("SELECT metodo, COUNT(*) AS pagos, SUM(monto) AS total FROM pagos.vw_pagos_resumen "
                                              "WHERE estado = 'APROBADO' GROUP BY metodo ORDER BY total DESC")
    d["citas_por_estado"] = azure.consulta("SELECT estado, COUNT(*) AS total FROM agenda.citas GROUP BY estado")
    d["examenes_top"] = azure.consulta("SELECT TOP (10) t.nombre, COUNT(*) AS veces FROM laboratorio.solicitud_detalle d "
                                       "JOIN laboratorio.tipos_examen t ON t.id = d.tipo_examen_id GROUP BY t.nombre "
                                       "ORDER BY veces DESC")
    return jsonify(d)


@blp.route("/replicacion")
@requiere("ADMIN")
def replicacion():
    """Estado de la sincronización hacia Supabase y MongoDB (pendientes, errores, lag, ejecuciones)."""
    return jsonify({
        "resumen": azure.consulta("SELECT * FROM replicacion.vw_estado_replicacion"),
        "ultimas_ejecuciones": azure.consulta("SELECT TOP (20) * FROM replicacion.sync_ejecuciones ORDER BY id DESC"),
        "instancia": breaker.estado(),
    })


@blp.route("/auditoria")
@blp.arguments(AuditoriaQuery, location="query")
@requiere("ADMIN")
def auditoria(q):
    cond, params = filtros([("tabla = ?", q["tabla"]), ("registro_id = ?", q["registro_id"])])
    base = ("SELECT * FROM (SELECT a.*, ur.email AS usuario_email, i.nombre_persona, i.cuentas_persona, i.otras_cuentas "
            "FROM auditoria.auditoria_cambios a "
            "LEFT JOIN seguridad.vw_usuarios_roles ur ON ur.usuario_id = TRY_CAST(a.usuario_app AS INT) "
            "OUTER APPLY (SELECT TOP (1) v.nombre_persona, v.cuentas_persona, v.otras_cuentas "
            "             FROM seguridad.vw_identidad_cuentas v "
            "             WHERE v.usuario_id = TRY_CAST(a.usuario_app AS INT) "
            "             ORDER BY v.cuentas_persona DESC) i) x WHERE 1=1" + cond)
    return jsonify(pagina(base, params, "id DESC", q["page"], q["size"]))


@blp.route("/logs")
@blp.arguments(LogsQuery, location="query")
@requiere("ADMIN")
def logs(q):
    cond, params = filtros([("nivel = ?", q["nivel"]), ("origen = ?", q["origen"])])
    base = "SELECT * FROM auditoria.log_eventos WHERE 1=1" + cond
    return jsonify(pagina(base, params, "id DESC", q["page"], q["size"]))


@blp.route("/accesos")
@blp.arguments(PaginacionQuery, location="query")
@requiere("ADMIN")
def accesos(q):
    return jsonify(pagina("SELECT id, usuario_id, email, exito, motivo, ip, created_at FROM auditoria.accesos",
                          [], "id DESC", q["page"], q["size"]))
