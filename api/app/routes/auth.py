"""Servicio de autenticación: registro de pacientes, login JWT, refresh, logout, perfil."""
from datetime import datetime, timezone

from flask import current_app, g, jsonify, request
from flask_jwt_extended import (create_access_token, create_refresh_token, decode_token, get_jwt,
                                get_jwt_identity, jwt_required)
from flask_smorest import Blueprint
from werkzeug.security import check_password_hash, generate_password_hash

from ..db import azure
from ..errors import ApiError
from ..schemas import LoginSchema, PasswordSchema, RegistroSchema
from ..security import requiere
from ..util import creado

blp = Blueprint("auth", __name__, url_prefix="/api/auth", description="Autenticación y perfil (JWT)")

HASH_METODO = "pbkdf2:sha256:600000"


def _ip():
    return (request.headers.get("X-Forwarded-For", request.remote_addr or "").split(",")[0].strip())[:45]


def _ua():
    return (request.headers.get("User-Agent") or "")[:300]


def _emitir_tokens(u: dict) -> dict:
    roles = [r for r in (u.get("roles") or "").split(",") if r]
    permisos = [p for p in (u.get("permisos") or "").split(",") if p]
    # Solo el id de la ficha del rol actual: las fichas históricas no dan permisos
    claims = {"email": u["email"], "nombre": u.get("nombre_completo"), "roles": roles, "permisos": permisos,
              "paciente_id": u.get("paciente_id") if "PACIENTE" in roles else None,
              "medico_id": u.get("medico_id") if "MEDICO" in roles else None,
              "laboratorista_id": u.get("laboratorista_id") if "LABORATORISTA" in roles else None}
    identidad = str(u["usuario_id"])
    access = create_access_token(identity=identidad, additional_claims=claims, fresh=True)
    refresh = create_refresh_token(identity=identidad, additional_claims={"email": u["email"]})
    datos = decode_token(refresh)
    azure.sp("seguridad.sp_guardar_refresh_token", usuario_id=u["usuario_id"], jti=datos["jti"],
             expira_en=datetime.fromtimestamp(datos["exp"], tz=timezone.utc).replace(tzinfo=None),
             ip=_ip(), user_agent=_ua())
    return {"access_token": access, "refresh_token": refresh, "token_type": "Bearer",
            "expires_in": int(current_app.config["JWT_ACCESS_TOKEN_EXPIRES"].total_seconds()),
            "usuario": {"id": u["usuario_id"], **claims}}


@blp.route("/registro", methods=["POST"])
@blp.arguments(RegistroSchema)
@blp.doc(security=[])
def registro(d):
    """Registro de paciente desde el portal (crea usuario + rol PACIENTE + ficha del paciente)."""
    filas = azure.sp("seguridad.sp_registrar_paciente", email=d["email"].lower(),
                     password_hash=generate_password_hash(d["password"], method=HASH_METODO),
                     cedula=d["cedula"], nombres=d["nombres"].strip(), apellidos=d["apellidos"].strip(),
                     fecha_nacimiento=d["fecha_nacimiento"], sexo=d["sexo"], telefono=d["telefono"],
                     direccion=d["direccion"], tipo_sangre=d["tipo_sangre"], alergias=d["alergias"],
                     contacto_emergencia=d["contacto_emergencia"], usuario_id=None, paciente_id=None)
    return creado({"mensaje": "Paciente registrado correctamente.", **filas[0]})


@blp.route("/login", methods=["POST"])
@blp.arguments(LoginSchema)
@blp.doc(security=[])
def login(d):
    """Inicia sesión. Bloquea la cuenta 15 min tras 5 intentos fallidos."""
    email = d["email"].lower()
    filas = azure.sp_lectura("seguridad.sp_obtener_usuario_login", email=email)
    u = filas[0] if filas else None

    def fallo(motivo, status=401, mensaje="Credenciales inválidas.", codigo="CREDENCIALES_INVALIDAS"):
        azure.sp("seguridad.sp_registrar_acceso", email=email, exito=0, ip=_ip(), user_agent=_ua(), motivo=motivo)
        raise ApiError(status, mensaje, codigo)

    if not u:
        fallo("Usuario inexistente")
    if u["bloqueado_hasta"] and u["bloqueado_hasta"] > datetime.utcnow():
        minutos = max(1, int((u["bloqueado_hasta"] - datetime.utcnow()).total_seconds() // 60) + 1)
        fallo("Cuenta bloqueada", 423, f"Cuenta bloqueada temporalmente por intentos fallidos. Intente en {minutos} min.",
              "CUENTA_BLOQUEADA")
    if not check_password_hash(u["password_hash"], d["password"]):
        fallo("Contraseña incorrecta")
    if not u["activo"]:
        fallo("Cuenta inactiva", 403, "La cuenta está desactivada.", "CUENTA_INACTIVA")

    azure.sp("seguridad.sp_registrar_acceso", email=email, exito=1, ip=_ip(), user_agent=_ua(), motivo=None)
    g.usuario_id = u["usuario_id"]
    return jsonify(_emitir_tokens(u))


@blp.route("/refresh", methods=["POST"])
@jwt_required(refresh=True)
def refresh():
    """Renueva el access token con el refresh token (rotación: el refresh usado se revoca)."""
    jwt_data = get_jwt()
    estado = azure.sp_lectura("seguridad.sp_validar_refresh_token", jti=jwt_data["jti"])
    if not estado or not estado[0]["valido"]:
        raise ApiError(401, "Refresh token inválido o revocado.", "TOKEN_REVOCADO")
    filas = azure.sp_lectura("seguridad.sp_obtener_usuario_login", email=jwt_data["email"])
    if not filas or not filas[0]["activo"] or str(filas[0]["usuario_id"]) != get_jwt_identity():
        raise ApiError(401, "Usuario no válido.", "TOKEN_INVALIDO")
    azure.sp("seguridad.sp_revocar_refresh_token", jti=jwt_data["jti"])
    return jsonify(_emitir_tokens(filas[0]))


@blp.route("/logout", methods=["POST"])
@jwt_required(refresh=True)
def logout():
    """Cierra sesión revocando el refresh token (enviar el refresh token como Bearer)."""
    azure.sp("seguridad.sp_revocar_refresh_token", jti=get_jwt()["jti"])
    return jsonify({"mensaje": "Sesión cerrada."})


@blp.route("/me")
@requiere()
def perfil():
    """Perfil del usuario autenticado."""
    u = azure.uno("SELECT usuario_id, email, activo, email_verificado, ultimo_acceso, roles, paciente_id, medico_id, "
                  "laboratorista_id, nombre_completo FROM seguridad.vw_usuarios_roles WHERE usuario_id = ?", g.usuario_id)
    if not u:
        raise ApiError(404, "Usuario no encontrado.", "NO_ENCONTRADO")
    if u["paciente_id"]:
        u["paciente"] = azure.uno("SELECT id, cedula, nombres, apellidos, fecha_nacimiento, sexo, telefono, email, "
                                  "direccion, tipo_sangre, alergias, contacto_emergencia FROM clinica.pacientes "
                                  "WHERE id = ?", u["paciente_id"])
    return jsonify(u)


@blp.route("/password", methods=["PUT"])
@blp.arguments(PasswordSchema)
@requiere()
def cambiar_password(d):
    """Cambia la contraseña (invalida todas las sesiones de refresh)."""
    filas = azure.sp_lectura("seguridad.sp_obtener_usuario_login", email=g.claims["email"])
    if not filas or not check_password_hash(filas[0]["password_hash"], d["actual"]):
        raise ApiError(401, "La contraseña actual no es correcta.", "CREDENCIALES_INVALIDAS")
    azure.sp("seguridad.sp_cambiar_password", usuario_id=g.usuario_id,
             nuevo_hash=generate_password_hash(d["nueva"], method=HASH_METODO))
    return jsonify({"mensaje": "Contraseña actualizada. Vuelva a iniciar sesión en sus otros dispositivos."})
