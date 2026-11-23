"""Health checks para Nginx / Azure Load Balancer y verificación de modo de operación."""
from flask import current_app, jsonify
from flask_smorest import Blueprint

from ..db import azure, contingencia
from ..db.disponibilidad import breaker

blp = Blueprint("salud", __name__, description="Disponibilidad de la instancia y de las bases de datos")


@blp.route("/health")
@blp.doc(security=[])
def vivo():
    """Liveness: la instancia responde (usado por el health probe del balanceador)."""
    return jsonify({"status": "UP", "instancia": current_app.config["INSTANCE_NAME"], "modo": breaker.modo})


@blp.route("/health/ready")
@blp.doc(security=[])
def listo():
    """Readiness: estado de Azure SQL y Supabase, y modo actual (AZURE / CONTINGENCIA)."""
    az = azure.ping()
    sb = contingencia.ping()
    operativo = az.get("estado") == "UP" or sb.get("estado") == "UP"
    cuerpo = {"status": "UP" if operativo else "DOWN", "instancia": current_app.config["INSTANCE_NAME"],
              "azure_sql": az, "supabase": sb, "breaker": breaker.estado()}
    return jsonify(cuerpo), (200 if operativo else 503)
