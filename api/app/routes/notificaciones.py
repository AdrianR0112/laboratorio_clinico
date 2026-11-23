"""Servicio de notificaciones (cola de correos enviada con Resend)."""
from flask import current_app, jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..schemas import NotificacionesQuery
from ..security import requiere
from ..services.correo import procesar_cola
from ..util import filtros, pagina

blp = Blueprint("notificaciones", __name__, url_prefix="/api/notificaciones", description="Servicio de notificaciones")


@blp.route("")
@blp.arguments(NotificacionesQuery, location="query")
@requiere("ADMIN")
def listar(q):
    cond, params = filtros([("n.estado = ?", q["estado"])])
    base = ("SELECT n.id, n.email_destino, pl.codigo AS plantilla, n.estado, n.intentos, n.proveedor, "
            "n.proveedor_message_id, n.ultimo_error, n.entidad, n.entidad_id, n.programada_en, n.enviada_en, "
            "n.created_at FROM notificaciones.notificaciones n JOIN notificaciones.plantillas pl "
            "ON pl.id = n.plantilla_id WHERE 1=1" + cond)
    return jsonify(pagina(base, params, "n.id DESC", q["page"], q["size"]))


@blp.route("/procesar", methods=["POST"])
@requiere("ADMIN")
def procesar():
    """Envía ahora un lote de la cola (el worker lo hace periódicamente)."""
    return jsonify(procesar_cola(azure, current_app.config["RESEND_API_KEY"], current_app.config["MAIL_FROM"]))
