"""Fábrica de la aplicación Flask."""
import json
import logging
import sys
import time
import uuid
from datetime import date, datetime, time as dtime
from decimal import Decimal

from flask import Flask, g, request
from flask.json.provider import DefaultJSONProvider
from flask_cors import CORS
from flask_jwt_extended import JWTManager
from flask_smorest import Api

from .config import Config
from .db import azure, contingencia
from .db.disponibilidad import breaker
from .errors import registrar_manejadores


class JSONLaboratorio(DefaultJSONProvider):
    """Serializa Decimal, fechas, horas y ROWVERSION (bytes) devueltos por pyodbc."""
    ensure_ascii = False
    sort_keys = False

    @staticmethod
    def default(o):
        if isinstance(o, Decimal):
            return float(o)
        if isinstance(o, datetime):
            return o.isoformat()
        if isinstance(o, (date, dtime)):
            return o.isoformat()
        if isinstance(o, (bytes, bytearray)):
            return o.hex()
        return DefaultJSONProvider.default(o)


class _FormatoJSON(logging.Formatter):
    def format(self, r: logging.LogRecord) -> str:
        datos = {"ts": datetime.utcnow().isoformat(timespec="milliseconds") + "Z", "nivel": r.levelname,
                 "logger": r.name, "mensaje": r.getMessage(), "instancia": Config.INSTANCE_NAME}
        for k in ("request_id", "metodo", "ruta", "status", "duracion_ms", "usuario_id", "origen_datos"):
            if hasattr(r, k):
                datos[k] = getattr(r, k)
        if r.exc_info:
            datos["excepcion"] = self.formatException(r.exc_info)
        return json.dumps(datos, ensure_ascii=False)


def _configurar_logs():
    h = logging.StreamHandler(sys.stdout)
    h.setFormatter(_FormatoJSON())
    raiz = logging.getLogger()
    raiz.handlers = [h]
    raiz.setLevel(logging.INFO)


def create_app(config=Config) -> Flask:
    _configurar_logs()
    config.validar()

    app = Flask(__name__)
    app.json = JSONLaboratorio(app)
    app.config.from_object(config)

    azure.init(config)
    contingencia.init(config)

    CORS(app, origins=config.CORS_ORIGINS.split(","), expose_headers=["ETag", "X-Request-ID", "X-Instance",
                                                                     "X-Data-Source", "Location",
                                                                     "Content-Disposition", "X-Content-SHA256"])
    jwt = JWTManager(app)
    _callbacks_jwt(jwt)

    api = Api(app)
    from .routes import (admin, auth, catalogo, citas, examenes, notificaciones, pacientes, pagos, publico, reportes,
                         resultados, salud, tratamientos, usuarios)
    for modulo in (salud, auth, usuarios, publico, pacientes, citas, examenes, resultados, pagos, tratamientos,
                   notificaciones, catalogo, reportes, admin):
        api.register_blueprint(modulo.blp)

    from .soap.servicio import bp as soap_bp
    app.register_blueprint(soap_bp)

    registrar_manejadores(app)
    _hooks(app)
    return app


def _callbacks_jwt(jwt: JWTManager):
    from flask import jsonify

    def _err(msg, codigo, status=401):
        return jsonify({"error": True, "status": status, "mensaje": msg, "codigo": codigo,
                        "request_id": getattr(g, "request_id", None)}), status

    jwt.unauthorized_loader(lambda m: _err("Se requiere autenticación (token Bearer).", "NO_AUTENTICADO"))
    jwt.invalid_token_loader(lambda m: _err("Token inválido.", "TOKEN_INVALIDO"))
    jwt.expired_token_loader(lambda h, p: _err("El token ha expirado.", "TOKEN_EXPIRADO"))
    jwt.revoked_token_loader(lambda h, p: _err("El token fue revocado.", "TOKEN_REVOCADO"))
    jwt.needs_fresh_token_loader(lambda h, p: _err("Se requiere un token reciente.", "TOKEN_NO_FRESCO"))


def _hooks(app: Flask):
    log = logging.getLogger("api.acceso")

    @app.before_request
    def _inicio():
        g.t0 = time.perf_counter()
        g.request_id = (request.headers.get("X-Request-ID") or uuid.uuid4().hex)[:64]
        g.usuario_id = None
        g.origen_datos = "azure"

    @app.after_request
    def _fin(resp):
        dur = round((time.perf_counter() - g.get("t0", time.perf_counter())) * 1000, 1)
        resp.headers["X-Request-ID"] = g.get("request_id", "")
        resp.headers["X-Instance"] = app.config["INSTANCE_NAME"]
        resp.headers["X-Data-Source"] = g.get("origen_datos", "azure")
        resp.headers["X-Response-Time-ms"] = str(dur)
        resp.headers["X-Content-Type-Options"] = "nosniff"
        resp.headers["X-Frame-Options"] = "DENY"
        resp.headers["Cache-Control"] = resp.headers.get("Cache-Control", "no-store")
        if request.path not in ("/health",):
            log.info("%s %s %s", request.method, request.path, resp.status_code,
                     extra={"request_id": g.get("request_id"), "metodo": request.method, "ruta": request.path,
                            "status": resp.status_code, "duracion_ms": dur, "usuario_id": g.get("usuario_id"),
                            "origen_datos": g.get("origen_datos")})
        if resp.status_code >= 500 and not breaker.abierto() and request.path.startswith("/api"):
            azure.registrar_log("ERROR", f"{request.method} {request.path} -> {resp.status_code}",
                                endpoint=request.path, metodo=request.method, status=resp.status_code,
                                duracion_ms=int(dur), usuario_id=g.get("usuario_id"),
                                correlation_id=g.get("request_id"))
        return resp
