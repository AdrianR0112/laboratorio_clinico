"""Configuración leída exclusivamente de variables de entorno (ver .env.example)."""
import os
from datetime import timedelta
from pathlib import Path

# Cargar .env automáticamente cuando se ejecuta localmente (sin Docker)
try:
    from dotenv import load_dotenv
    _env_path = Path(__file__).resolve().parent.parent / ".env"
    if _env_path.exists():
        load_dotenv(dotenv_path=_env_path, override=False)
except ImportError:
    pass  # En Docker las variables ya vienen del env_file; python-dotenv es opcional


def _bool(nombre: str, defecto: bool = False) -> bool:
    return os.getenv(nombre, str(defecto)).strip().lower() in ("1", "true", "yes", "si", "sí")


class Config:
    INSTANCE_NAME = os.getenv("INSTANCE_NAME", "api1")
    PUBLIC_BASE_URL = os.getenv("PUBLIC_BASE_URL", "http://localhost:8000")

    # Azure SQL (usuario de mínimo privilegio app_api)
    DB_SERVER = os.getenv("DB_SERVER", "")
    DB_DATABASE = os.getenv("DB_DATABASE", "")
    DB_USER = os.getenv("DB_USER", "")
    DB_PASS = os.getenv("DB_PASS", "")
    DB_DRIVER = os.getenv("DB_DRIVER", "ODBC Driver 18 for SQL Server")
    DB_LOGIN_TIMEOUT = int(os.getenv("DB_LOGIN_TIMEOUT", "15"))
    DB_QUERY_TIMEOUT = int(os.getenv("DB_QUERY_TIMEOUT", "30"))
    DB_MAX_REINTENTOS = int(os.getenv("DB_MAX_REINTENTOS", "3"))
    # Segundos que la instancia permanece en modo contingencia antes de volver a probar Azure
    CIRCUITO_ABIERTO_SEG = int(os.getenv("CIRCUITO_ABIERTO_SEG", "30"))

    # Supabase (contingencia de solo lectura). Vacío = deshabilitado
    SUPABASE_DSN = os.getenv("SUPABASE_DSN", "")
    # MongoDB Atlas (solo lo usa el worker). Vacío = deshabilitado
    MONGO_URI = os.getenv("MONGO_URI", "")
    MONGO_DB = os.getenv("MONGO_DB", "laboratorio_clinico")

    # JWT
    JWT_SECRET_KEY = os.getenv("JWT_SECRET", "")
    JWT_ACCESS_TOKEN_EXPIRES = timedelta(minutes=int(os.getenv("JWT_ACCESS_MIN", "30")))
    JWT_REFRESH_TOKEN_EXPIRES = timedelta(days=int(os.getenv("JWT_REFRESH_DIAS", "7")))
    JWT_ERROR_MESSAGE_KEY = "mensaje"

    # Correo (Resend)
    RESEND_API_KEY = os.getenv("RESEND_API_KEY", "")
    MAIL_FROM = os.getenv("MAIL_FROM", "")

    # Pagos
    # Pagos: PayPal Sandbox (Orders API v2) + transferencia / QR verificados por el laboratorio
    PAYPAL_CLIENT_ID = os.getenv("PAYPAL_CLIENT_ID", "")
    PAYPAL_CLIENT_SECRET = os.getenv("PAYPAL_CLIENT_SECRET", "")
    PAYPAL_API_BASE = os.getenv("PAYPAL_API_BASE", "https://api-m.sandbox.paypal.com").rstrip("/")
    PAYPAL_WEBHOOK_ID = os.getenv("PAYPAL_WEBHOOK_ID", "")
    PORTAL_PACIENTE_URL = os.getenv("PORTAL_PACIENTE_URL", "http://localhost:5000").rstrip("/")
    PAGO_MINUTOS_EXPIRACION = int(os.getenv("PAGO_MINUTOS_EXPIRACION", "30"))
    PAGO_HORAS_EXPIRACION_MANUAL = int(os.getenv("PAGO_HORAS_EXPIRACION_MANUAL", "48"))
    BANCO = {
        "banco": os.getenv("BANCO_NOMBRE", "Banco de Pruebas (ficticio)"),
        "cuenta": os.getenv("BANCO_CUENTA", "2200000000"),
        "tipo": os.getenv("BANCO_TIPO", "Ahorros"),
        "titular": os.getenv("BANCO_TITULAR", "Laboratorio Clínico BioAndes (ficticio)"),
        "identificacion": os.getenv("BANCO_IDENTIFICACION", "1890000000001"),
    }

    # SOAP (interoperabilidad con sistemas externos)
    SOAP_API_KEY = os.getenv("SOAP_API_KEY", "")

    # Validaciones
    VALIDAR_DIGITO_CEDULA = _bool("VALIDAR_DIGITO_CEDULA", False)  # datos semilla son sintéticos
    CORS_ORIGINS = os.getenv("CORS_ORIGINS", "*")

    # Flask / OpenAPI
    MAX_CONTENT_LENGTH = 1 * 1024 * 1024
    JSON_SORT_KEYS = False
    API_TITLE = "API Laboratorio Clínico Distribuido"
    API_VERSION = "1.0.0"
    OPENAPI_VERSION = "3.0.3"
    OPENAPI_URL_PREFIX = "/"
    OPENAPI_SWAGGER_UI_PATH = "/docs"
    OPENAPI_SWAGGER_UI_URL = "https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.17.14/"
    API_SPEC_OPTIONS = {
        "info": {"description": "Servicios REST de citas, pagos, exámenes/resultados, tratamientos y "
                                "notificaciones. Autenticación JWT (Bearer)."},
        "components": {"securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}}},
        "security": [{"bearerAuth": []}],
    }

    @classmethod
    def validar(cls):
        faltan = [n for n in ("DB_SERVER", "DB_DATABASE", "DB_USER", "DB_PASS", "JWT_SECRET_KEY") if not getattr(cls, n)]
        if faltan:
            raise RuntimeError(f"Faltan variables de entorno obligatorias: {', '.join(faltan)}")
        if len(cls.JWT_SECRET_KEY) < 32:
            raise RuntimeError("JWT_SECRET debe tener al menos 32 caracteres")
