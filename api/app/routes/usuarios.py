"""Administración de usuarios, roles y permisos (solo ADMIN)."""
from contextlib import contextmanager
from flask import jsonify, g
from flask_smorest import Blueprint
from werkzeug.security import generate_password_hash

from ..db import azure
from ..errors import ApiError
from ..schemas import EstadoUsuarioSchema, RolesSchema, UsuariosQuery
from ..security import requiere
from ..db.concurrencia import transaccion, _tomar
from ..concurrencia import version_usuario, version_requerida, comprobar, version
from ..util import creado, pagina, a_json
from ..schemas_usuarios import AltaPersonalSchema, EditarUsuarioSchema, CambioRolSchema
from .auth import HASH_METODO

blp = Blueprint("usuarios", __name__, url_prefix="/api/usuarios", description="Gestión de usuarios y roles")


@blp.route("/personal", methods=["POST"])
@blp.arguments(AltaPersonalSchema)
@requiere("ADMIN")
def crear_personal(d):
    """Crea un médico, laboratorista o administrador."""
    hash_clave = generate_password_hash(d["password"], method=HASH_METODO)
    with transaccion("admin:usuarios:accesos") as db:
        _exigir_admin(db)
        filas = db.sp("seguridad.sp_crear_personal", rol_codigo=d["rol"], email=d["email"].lower(),
                         password_hash=hash_clave,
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
    resultado = pagina(base, params, "usuario_id", q["page"], q["size"])
    for u in resultado["items"]:
        u["etag"] = version_usuario(u)
    respuesta = jsonify(resultado)
    respuesta.headers["Cache-Control"] = "no-store"
    return respuesta


def _leer_usuario(db, usuario_id):
    u = db.uno("SELECT * FROM seguridad.vw_usuarios_roles WHERE usuario_id = ?", usuario_id)
    if not u:
        raise ApiError(404, "Usuario no encontrado.", "NO_ENCONTRADO")
    return u


def _respuesta_usuario(u):
    u["etag"] = version_usuario(u)
    respuesta = jsonify(u)
    respuesta.headers["ETag"] = u["etag"]
    respuesta.headers["Cache-Control"] = "no-store"
    return respuesta


@blp.route("/<int:usuario_id>")
@requiere("ADMIN")
def obtener(usuario_id):
    with transaccion(f"admin:usuario:{usuario_id}", modo="Shared") as db:
        return _respuesta_usuario(_leer_usuario(db, usuario_id))


@contextmanager
def _edicion(usuario_id):
    # El bloqueo global protege la regla de conservar al menos un administrador.
    # El individual coordina con las lecturas y con la entrega anterior.
    with transaccion("admin:usuarios:accesos") as db:
        _tomar(db, f"admin:usuario:{usuario_id}", "Transaction", "Exclusive", 5000)
        _exigir_admin(db)
        yield db


def _exigir_admin(db):
    actor = _leer_usuario(db, g.usuario_id)
    if not actor['activo'] or 'ADMIN' not in _roles(actor):
        raise ApiError(403, "Su cuenta ya no tiene acceso administrativo.", "PROHIBIDO")


def _roles(u):
    return set(filter(None, (u.get('roles') or '').split(',')))


def _validar_acceso(db, actual, nuevos, activo):
    if not nuevos:
        raise ApiError(422, "Asigne al menos un rol.", "VALIDACION")
    if len(nuevos) != 1:
        raise ApiError(422, "Cada cuenta tiene un solo rol. Para cambiarlo use «Cambiar rol».", "UN_SOLO_ROL")
    if actual['usuario_id']==g.usuario_id and (not activo or 'ADMIN' not in nuevos):
        raise ApiError(422, "No puede dar de baja su propia cuenta ni quitarse el acceso administrador.", "CUENTA_PROPIA")
    if actual['activo'] and 'ADMIN' in _roles(actual) and (not activo or 'ADMIN' not in nuevos):
        restantes = db.uno("SELECT COUNT(*) AS n FROM seguridad.vw_usuarios_roles "
                           "WHERE activo=1 AND usuario_id<>? AND (','+roles+',') LIKE '%,ADMIN,%'", actual['usuario_id'])
        if not restantes or restantes['n']==0:
            raise ApiError(422, "Debe quedar al menos un administrador activo.", "ULTIMO_ADMIN")
    for rol, campo in [('MEDICO','medico_id'),('LABORATORISTA','laboratorista_id'),('PACIENTE','paciente_id')]:
        if rol in nuevos-_roles(actual) and not actual.get(campo):
            raise ApiError(422, f"Esta cuenta no tiene un perfil {rol.lower()} asociado.", "PERFIL_REQUERIDO")


def _guardar_acceso(db, actual, nuevos, activo):
    anteriores = _roles(actual)
    for rol in sorted(anteriores-nuevos):
        db.sp("seguridad.sp_asignar_rol", usuario_id=actual['usuario_id'], rol_codigo=rol, quitar=1)
    for rol in sorted(nuevos-anteriores):
        db.sp("seguridad.sp_asignar_rol", usuario_id=actual['usuario_id'], rol_codigo=rol, quitar=0)
    if bool(actual['activo']) != bool(activo):
        db.sp("seguridad.sp_cambiar_estado_usuario", usuario_id=actual['usuario_id'], activo=activo)


@blp.route("/<int:usuario_id>/roles", methods=["PUT"])
@blp.arguments(RolesSchema)
@requiere("ADMIN")
def roles(d, usuario_id):
    recibida = version_requerida()
    agregar, quitar = set(d['agregar']), set(d['quitar'])
    if agregar & quitar:
        raise ApiError(422, "No se puede agregar y quitar el mismo rol a la vez.", "VALIDACION")
    with _edicion(usuario_id) as db:
        actual = _leer_usuario(db, usuario_id)
        comprobar(recibida, version_usuario(actual))
        nuevos = (_roles(actual)-quitar)|agregar
        _validar_acceso(db, actual, nuevos, actual['activo'])
        _guardar_acceso(db, actual, nuevos, actual['activo'])
        return _respuesta_usuario(_leer_usuario(db, usuario_id))


@blp.route("/<int:usuario_id>/estado", methods=["PATCH"])
@blp.arguments(EstadoUsuarioSchema)
@requiere("ADMIN")
def estado(d, usuario_id):
    return _cambiar_estado(usuario_id, d['activo'])


def _cambiar_estado(usuario_id, activo):
    recibida = version_requerida()
    with _edicion(usuario_id) as db:
        actual = _leer_usuario(db, usuario_id)
        comprobar(recibida, version_usuario(actual))
        _validar_acceso(db, actual, _roles(actual), activo)
        _guardar_acceso(db, actual, _roles(actual), activo)
        return _respuesta_usuario(_leer_usuario(db, usuario_id))


@blp.route("/<int:usuario_id>", methods=["DELETE"])
@requiere("ADMIN")
def dar_baja(usuario_id):
    """Baja lógica reversible. No elimina fichas, pagos, citas ni resultados."""
    return _cambiar_estado(usuario_id, False)


def _ficha(db, usuario_id):
    u = _leer_usuario(db, usuario_id)
    perfiles = []
    for tipo, tabla, campos in (
        ('PACIENTE','pacientes', 'NULL AS especialidad_id, NULL AS registro_profesional, NULL AS area'),
        ('MEDICO','medicos', 'especialidad_id, registro_profesional, NULL AS area'),
        ('LABORATORISTA','laboratoristas', 'NULL AS especialidad_id, registro_profesional, area'),
    ):
        # Identificadores proceden exclusivamente de esta lista fija.
        for p in db.consulta(f"SELECT id, cedula, nombres, apellidos, telefono, {campos} "
                             f"FROM clinica.{tabla} WHERE usuario_id=? ORDER BY id", usuario_id):
            perfiles.append(dict(p,tipo=tipo))
    u['perfiles'] = perfiles
    u['roles_lista'] = sorted(_roles(u))
    return u


def _version_ficha(u):
    return version({'cuenta': version_usuario(u), 'perfiles': u['perfiles']})


def _respuesta_ficha(u):
    u['etag'] = _version_ficha(u)
    respuesta = jsonify(u)
    respuesta.headers['ETag'] = u['etag']
    respuesta.headers['Cache-Control'] = 'no-store'
    return respuesta


@blp.route("/<int:usuario_id>/ficha")
@requiere("ADMIN")
def ficha(usuario_id):
    with transaccion(f"admin:usuario:{usuario_id}", modo="Shared") as db:
        return _respuesta_ficha(_ficha(db, usuario_id))


@blp.route("/<int:usuario_id>", methods=["PUT"])
@blp.arguments(EditarUsuarioSchema)
@requiere("ADMIN")
def editar(d, usuario_id):
    recibida = version_requerida()
    with _edicion(usuario_id) as db:
        actual = _ficha(db, usuario_id)
        comprobar(recibida, _version_ficha(actual))
        claves = lambda perfiles: {(p['tipo'],p['id']) for p in perfiles}
        if claves(d['perfiles']) != claves(actual['perfiles']):
            raise ApiError(422, "Solo puede editar las fichas asociadas a esta cuenta.", "PERFIL_INVALIDO")
        nuevos = set(d['roles'])
        _validar_acceso(db, actual, nuevos, d['activo'])
        disponible = db.uno("SELECT OBJECT_ID(N'seguridad.sp_admin_editar_ficha', N'P') AS id")
        if not disponible or disponible['id'] is None:
            raise ApiError(503, "La edición de datos personales aún no está habilitada en el servidor.", "EDICION_NO_INSTALADA")
        for p in d['perfiles']:
            p['nombres'],p['apellidos'] = p['nombres'].strip(),p['apellidos'].strip()
        db.sp("seguridad.sp_admin_editar_ficha", usuario_id=usuario_id,
              email=d['email'].strip().lower(), perfiles_json=a_json(d['perfiles']))
        _guardar_acceso(db, actual, nuevos, d['activo'])
        return _respuesta_ficha(_ficha(db, usuario_id))


@blp.route("/<int:usuario_id>/rol", methods=["PUT"])
@blp.arguments(CambioRolSchema)
@requiere("ADMIN")
def cambiar_rol(d, usuario_id):
    """Cambia el único rol de una cuenta de personal (lo reemplaza, no lo acumula)."""
    recibida = version_requerida()
    if usuario_id == g.usuario_id:
        raise ApiError(422, "No puede cambiar el rol de su propia cuenta.", "CUENTA_PROPIA")
    with _edicion(usuario_id) as db:
        actual = _ficha(db, usuario_id)
        comprobar(recibida, _version_ficha(actual))
        db.sp("seguridad.sp_cambiar_rol_personal", usuario_id=usuario_id, rol_nuevo=d["rol"],
              especialidad_id=d["especialidad_id"], registro_profesional=d["registro_profesional"],
              area=d["area"])
        return _respuesta_ficha(_ficha(db, usuario_id))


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
