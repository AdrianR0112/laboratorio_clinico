"""Administración de usuarios, roles y permisos (solo ADMIN)."""
from flask import jsonify
from flask_smorest import Blueprint
from werkzeug.security import generate_password_hash

from ..db import azure
from ..errors import ApiError
from ..schemas import EstadoUsuarioSchema, PersonalSchema, RolesSchema, UsuariosQuery
from ..security import requiere
from ..util import creado, pagina
from .auth import HASH_METODO

blp = Blueprint("usuarios", __name__, url_prefix="/api/usuarios", description="Gestión de usuarios y roles")


@blp.route("/personal", methods=["POST"])
@blp.arguments(PersonalSchema)
@requiere("ADMIN")
def crear_personal(d):
    """Crea un médico, laboratorista o administrador."""
    filas = azure.sp("seguridad.sp_crear_personal", rol_codigo=d["rol"], email=d["email"].lower(),
                     password_hash=generate_password_hash(d["password"], method=HASH_METODO),
                     cedula=d["cedula"], nombres=d["nombres"].strip(), apellidos=d["apellidos"].strip(),
                     telefono=d["telefono"], especialidad_id=d["especialidad_id"],
                     registro_profesional=d["registro_profesional"], area=d["area"],
                     usuario_id=None, personal_id=None)
    return creado(filas[0], f"/api/usuarios/{filas[0]['usuario_id']}")


@blp.route("")
@blp.arguments(UsuariosQuery, location="query")
@requiere("ADMIN")
def listar(q):
    """Lista usuarios con sus roles (sin datos sensibles)."""
    cond, params = "", []
    if q["rol"]:
        cond += " AND (',' + roles + ',') LIKE ?"
        params.append(f"%,{q['rol']},%")
    if q["buscar"]:
        cond += " AND (email LIKE ? OR nombre_completo LIKE ?)"
        params += [f"%{q['buscar']}%"] * 2
    base = ("SELECT usuario_id, email, activo, email_verificado, bloqueado_hasta, ultimo_acceso, roles, paciente_id, "
            "medico_id, laboratorista_id, nombre_completo FROM seguridad.vw_usuarios_roles WHERE 1=1" + cond)
    return jsonify(pagina(base, params, "usuario_id", q["page"], q["size"]))


def _usuario(usuario_id):
    u = azure.uno("SELECT * FROM seguridad.vw_usuarios_roles WHERE usuario_id = ?", usuario_id)
    if not u:
        raise ApiError(404, "Usuario no encontrado.", "NO_ENCONTRADO")
    return jsonify(u)


@blp.route("/<int:usuario_id>")
@requiere("ADMIN")
def obtener(usuario_id):
    return _usuario(usuario_id)


@blp.route("/<int:usuario_id>/roles", methods=["PUT"])
@blp.arguments(RolesSchema)
@requiere("ADMIN")
def roles(d, usuario_id):
    """Agrega o quita roles a un usuario."""
    for r in d["agregar"]:
        azure.sp("seguridad.sp_asignar_rol", usuario_id=usuario_id, rol_codigo=r, quitar=0)
    for r in d["quitar"]:
        azure.sp("seguridad.sp_asignar_rol", usuario_id=usuario_id, rol_codigo=r, quitar=1)
    return _usuario(usuario_id)


@blp.route("/<int:usuario_id>/estado", methods=["PATCH"])
@blp.arguments(EstadoUsuarioSchema)
@requiere("ADMIN")
def estado(d, usuario_id):
    """Activa o desactiva una cuenta (desactivar revoca sus sesiones)."""
    return jsonify(azure.sp("seguridad.sp_cambiar_estado_usuario", usuario_id=usuario_id, activo=d["activo"])[0])


@blp.route("/catalogos")
@requiere("ADMIN", "MEDICO", "LABORATORISTA")
def catalogos():
    """Roles, permisos y especialidades (para formularios del sistema transaccional)."""
    return jsonify({
        "roles": azure.consulta("SELECT id, codigo, nombre, descripcion FROM seguridad.roles ORDER BY id"),
        "permisos": azure.consulta("SELECT r.codigo AS rol, p.codigo AS permiso, p.modulo FROM seguridad.rol_permisos rp "
                                   "JOIN seguridad.roles r ON r.id = rp.rol_id JOIN seguridad.permisos p "
                                   "ON p.id = rp.permiso_id ORDER BY r.id, p.modulo, p.codigo"),
        "especialidades": azure.consulta("SELECT id, nombre FROM clinica.especialidades ORDER BY nombre"),
    })
