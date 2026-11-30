"""Excepciones de la API y traducción de errores de negocio (THROW 50xxx) a HTTP."""
import logging
import traceback
import pyodbc

from flask import g, jsonify, request
from marshmallow import ValidationError
from werkzeug.exceptions import HTTPException

log = logging.getLogger("api.errores")


class ApiError(Exception):
    def __init__(self, status: int, mensaje: str, codigo: str | int | None = None, detalle=None):
        super().__init__(mensaje)
        self.status, self.mensaje, self.codigo, self.detalle = status, mensaje, codigo, detalle


class NegocioError(ApiError):
    """Error lanzado por un procedimiento almacenado con THROW 50xxx."""

    # 409 = conflicto de concurrencia / estado; 404 = no encontrado; 422 = regla de negocio
    MAPA = {
        50001: 409, 50002: 409, 50003: 422, 50004: 404,
        50010: 409, 50011: 409, 50012: 409, 50013: 422, 50014: 404, 50015: 404, 50016: 409,
        50020: 409,
        50021: 400, 50022: 422, 50023: 422, 50024: 422,
        50030: 409, 50031: 409, 50032: 409, 50033: 404, 50034: 422,
        50040: 409, 50041: 422, 50042: 409, 50043: 422, 50044: 422, 50045: 404,
        50050: 422, 50060: 400,
        50070: 404, 50071: 409, 50072: 422, 50073: 404, 50074: 409, 50075: 409, 50076: 422,
    }

    def __init__(self, numero: int, mensaje: str):
        super().__init__(self.MAPA.get(numero, 422), mensaje, numero)


class AzureNoDisponible(ApiError):
    def __init__(self, mensaje="La base de datos principal no está disponible en este momento."):
        super().__init__(503, mensaje, "AZURE_NO_DISPONIBLE")


class SoloLectura(ApiError):
    def __init__(self):
        super().__init__(503, "Sistema en modo contingencia (solo lectura): la operación no puede "
                              "realizarse hasta que se restablezca la base principal.", "MODO_CONTINGENCIA")


def _respuesta(status, mensaje, codigo=None, detalle=None):
    cuerpo = {"error": True, "status": status, "mensaje": mensaje, "codigo": codigo,
              "request_id": getattr(g, "request_id", None)}
    if detalle is not None:
        cuerpo["detalle"] = detalle
    return jsonify(cuerpo), status


def registrar_manejadores(app):
    @app.errorhandler(ApiError)
    def _api_error(e: ApiError):
        # Escritura durante una caída de Azure: el sistema está en modo solo lectura
        if isinstance(e, AzureNoDisponible) and request.method not in ("GET", "HEAD", "OPTIONS"):
            e = SoloLectura()
        if e.status >= 500:
            log.warning("ApiError %s %s: %s", e.status, e.codigo, e.mensaje)
        return _respuesta(e.status, e.mensaje, e.codigo, e.detalle)

    @app.errorhandler(ValidationError)
    def _validacion(e: ValidationError):
        return _respuesta(422, "Datos de entrada inválidos.", "VALIDACION", e.messages)

    @app.errorhandler(HTTPException)
    def _http(e: HTTPException):
        detalle = None
        # flask-smorest/webargs adjunta los errores de validación en e.data["messages"]
        data = getattr(e, "data", None)
        if isinstance(data, dict) and "messages" in data:
            detalle = data["messages"]
            return _respuesta(e.code, "Datos de entrada inválidos.", "VALIDACION", detalle)
        return _respuesta(e.code, e.description or e.name, e.name.upper().replace(" ", "_"))

    @app.errorhandler(pyodbc.IntegrityError)
    def _integridad(e):
        # Dos altas pueden superar el EXISTS a la vez; la restricción UNIQUE decide.
        from .db.azure import numero_error
        if numero_error(e) in (2601, 2627):
            return _respuesta(409, "Ya existe un registro con estos datos únicos. Revise la lista antes de intentar de nuevo.",
                              "REGISTRO_DUPLICADO")
        return _no_controlado(e)

    @app.errorhandler(Exception)
    def _no_controlado(e: Exception):
        log.error("Error no controlado en %s %s: %s", request.method, request.path, e, exc_info=True)
        try:  # registro persistente del error (best effort; si Azure está caído se ignora)
            from .db import azure
            azure.registrar_log("ERROR", f"Error no controlado: {type(e).__name__}",
                                endpoint=request.path, metodo=request.method, status=500,
                                detalle=traceback.format_exc()[-3500:])
        except Exception:  # noqa: BLE001
            pass
        return _respuesta(500, "Error interno del servidor.", "ERROR_INTERNO")
