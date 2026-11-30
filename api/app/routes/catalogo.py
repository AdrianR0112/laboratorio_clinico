"""Administración del catálogo de exámenes (sistema transaccional Angular, rol ADMIN).

Las escrituras pasan por procedimientos almacenados (el usuario de la API no escribe tablas directamente);
los triggers de auditoría y outbox replican el TIPO_EXAMEN completo a Supabase y MongoDB.
Edición con control optimista: GET devuelve ETag y PUT exige If-Match.
"""
from flask import jsonify
from flask_smorest import Blueprint

from ..db import azure
from ..errors import ApiError, NegocioError
from ..db.concurrencia import transaccion
from ..concurrencia import version_categoria, version_requerida, comprobar
from ..schemas import CatalogoQuery, CategoriaSchema, ParametroSchema, TipoExamenSchema
from ..security import etag, if_match, requiere
from ..util import filtros

blp = Blueprint("catalogo", __name__, url_prefix="/api/catalogo",
                description="Catálogo de exámenes: categorías, tipos de examen y parámetros (ADMIN)")

_PERMISO = "examenes:catalogo"

_SELECT_EXAMEN = ("SELECT t.id, t.codigo, t.nombre, t.categoria_id, c.nombre AS categoria, t.descripcion, t.precio, "
                  "t.tipo_muestra, t.requiere_ayuno, t.preparacion, t.tiempo_entrega_horas, t.activo, t.created_at, "
                  "t.updated_at, t.row_ver, "
                  "(SELECT COUNT(*) FROM laboratorio.parametros_examen p WHERE p.tipo_examen_id = t.id) AS total_parametros, "
                  "(SELECT COUNT(*) FROM laboratorio.solicitud_detalle d WHERE d.tipo_examen_id = t.id) AS veces_solicitado "
                  "FROM laboratorio.tipos_examen t JOIN laboratorio.categorias_examen c ON c.id = t.categoria_id")


def _examen(examen_id: int, status: int = 200, db=azure):
    e = db.uno(_SELECT_EXAMEN + " WHERE t.id = ?", examen_id)
    if not e:
        raise ApiError(404, "Tipo de examen no encontrado.", "NO_ENCONTRADO")
    e["parametros"] = db.consulta(
        "SELECT p.id, p.nombre, p.unidad, p.valor_min, p.valor_max, p.referencia_texto, p.orden, "
        "(SELECT COUNT(*) FROM laboratorio.resultado_valores v WHERE v.parametro_id = p.id) AS resultados "
        "FROM laboratorio.parametros_examen p WHERE p.tipo_examen_id = ? ORDER BY p.orden, p.id", examen_id)
    rv = e.pop("row_ver", None)
    resp = jsonify(e)
    resp.status_code = status
    resp.headers["Cache-Control"] = "no-store"
    if rv:
        resp.headers["ETag"] = etag(rv)
    if status == 201:
        resp.headers["Location"] = f"/api/catalogo/examenes/{examen_id}"
    return resp


# --------------------------------------------------------------------------- categorías
@blp.route("/categorias")
@requiere("ADMIN", permiso=_PERMISO)
def categorias():
    """Categorías con el número de exámenes (activos y total)."""
    filas = azure.consulta(
        "SELECT c.id, c.nombre, c.descripcion, "
        "(SELECT COUNT(*) FROM laboratorio.tipos_examen t WHERE t.categoria_id = c.id) AS examenes, "
        "(SELECT COUNT(*) FROM laboratorio.tipos_examen t WHERE t.categoria_id = c.id AND t.activo = 1) AS activos "
        "FROM laboratorio.categorias_examen c ORDER BY c.nombre")
    for c in filas:
        c["etag"] = version_categoria(c)
    return jsonify(filas)


def _leer_categoria(db, categoria_id):
    c = db.uno("SELECT id, nombre, descripcion FROM laboratorio.categorias_examen WHERE id = ?", categoria_id)
    if not c:
        raise ApiError(404, "Categoría no encontrada.", "NO_ENCONTRADO")
    return c


def _categoria(categoria_id, status=200, db=azure):
    c = _leer_categoria(db, categoria_id)
    version = version_categoria(c)
    c["etag"] = version
    respuesta = jsonify(c)
    respuesta.status_code = status
    respuesta.headers["ETag"] = version
    respuesta.headers["Cache-Control"] = "no-store"
    return respuesta


@blp.route("/categorias/<int:categoria_id>")
@requiere("ADMIN", permiso=_PERMISO)
def obtener_categoria(categoria_id):
    return _categoria(categoria_id)


@blp.route("/categorias", methods=["POST"])
@blp.arguments(CategoriaSchema)
@requiere("ADMIN", permiso=_PERMISO)
def crear_categoria(d):
    r = azure.sp("laboratorio.sp_guardar_categoria_examen", categoria_id=None, nombre=d["nombre"].strip(),
                 descripcion=d["descripcion"])[0]
    return _categoria(r["categoria_id"], 201)


@blp.route("/categorias/<int:categoria_id>", methods=["PUT"])
@blp.arguments(CategoriaSchema)
@requiere("ADMIN", permiso=_PERMISO)
def editar_categoria(d, categoria_id):
    recibida = version_requerida()
    with transaccion(f"admin:categoria:{categoria_id}") as db:
        comprobar(recibida, version_categoria(_leer_categoria(db, categoria_id)))
        db.sp("laboratorio.sp_guardar_categoria_examen", categoria_id=categoria_id,
              nombre=d["nombre"].strip(), descripcion=d["descripcion"])
        return _categoria(categoria_id, db=db)


# --------------------------------------------------------------------------- tipos de examen
@blp.route("/examenes")
@blp.arguments(CatalogoQuery, location="query")
@requiere("ADMIN", permiso=_PERMISO)
def listar(q):
    """Todos los tipos de examen (incluye inactivos), con número de parámetros y de solicitudes."""
    cond, params = filtros([("t.categoria_id = ?", q["categoria_id"]),
                            ("t.activo = ?", None if q["activo"] is None else int(q["activo"]))])
    if q["buscar"]:
        cond += " AND (t.nombre LIKE ? OR t.codigo LIKE ?)"
        params += [f"%{q['buscar']}%"] * 2
    filas = azure.consulta(_SELECT_EXAMEN + " WHERE 1=1" + cond + " ORDER BY c.nombre, t.nombre", *params)
    for f in filas:
        f.pop("row_ver", None)
    return jsonify(filas)


@blp.route("/examenes/<int:examen_id>")
@requiere("ADMIN", permiso=_PERMISO)
def obtener(examen_id):
    """Detalle con parámetros. Devuelve ETag para editar con If-Match."""
    with transaccion(f"admin:examen:{examen_id}", modo="Shared") as db:
        return _examen(examen_id, db=db)


def _campos(d: dict) -> dict:
    return dict(codigo=d["codigo"], nombre=d["nombre"].strip(), categoria_id=d["categoria_id"], precio=d["precio"],
                tipo_muestra=d["tipo_muestra"].strip(), requiere_ayuno=int(d["requiere_ayuno"]),
                tiempo_entrega_horas=d["tiempo_entrega_horas"], activo=int(d["activo"]),
                descripcion=d["descripcion"], preparacion=d["preparacion"])


@blp.route("/examenes", methods=["POST"])
@blp.arguments(TipoExamenSchema)
@requiere("ADMIN", permiso=_PERMISO)
def crear(d):
    r = azure.sp("laboratorio.sp_guardar_tipo_examen", tipo_examen_id=None, row_ver=None, **_campos(d))[0]
    return _examen(r["tipo_examen_id"], 201)


@blp.route("/examenes/<int:examen_id>", methods=["PUT"])
@blp.arguments(TipoExamenSchema)
@requiere("ADMIN", permiso=_PERMISO)
def editar(d, examen_id):
    """Edita el examen (precio, muestra, preparación, activo...). Exige If-Match con el ETag vigente."""
    recibida = if_match(True)
    with transaccion(f"admin:examen:{examen_id}") as db:
        _comprobar_examen(db, examen_id, recibida)
        db.sp("laboratorio.sp_guardar_tipo_examen", tipo_examen_id=examen_id, row_ver=recibida, **_campos(d))
        return _examen(examen_id, db=db)


# --------------------------------------------------------------------------- parámetros
def _comprobar_examen(db, examen_id, recibida):
    # row_ver ya existe en la base original. Retener el bloqueo de fila hasta COMMIT.
    actual = db.uno("SELECT row_ver FROM laboratorio.tipos_examen WITH (UPDLOCK, HOLDLOCK) WHERE id = ?", examen_id)
    if not actual:
        raise ApiError(404, "Tipo de examen no encontrado.", "NO_ENCONTRADO")
    if bytes(actual["row_ver"]) != recibida:
        raise NegocioError(50020, "El examen cambió desde otra sesión. Revise los datos antes de guardar.")


def _parametro(d: dict) -> dict:
    return dict(nombre=d["nombre"].strip(), unidad=d["unidad"], valor_min=d["valor_min"], valor_max=d["valor_max"],
                referencia_texto=d["referencia_texto"], orden=d["orden"])


@blp.route("/examenes/<int:examen_id>/parametros", methods=["POST"])
@blp.arguments(ParametroSchema)
@requiere("ADMIN", permiso=_PERMISO)
def crear_parametro(d, examen_id):
    recibida = if_match(True)
    with transaccion(f"admin:examen:{examen_id}") as db:
        _comprobar_examen(db, examen_id, recibida)
        db.sp("laboratorio.sp_guardar_parametro_examen", tipo_examen_id=examen_id, parametro_id=None, **_parametro(d))
        return _examen(examen_id, 201, db=db)


@blp.route("/examenes/<int:examen_id>/parametros/<int:parametro_id>", methods=["PUT"])
@blp.arguments(ParametroSchema)
@requiere("ADMIN", permiso=_PERMISO)
def editar_parametro(d, examen_id, parametro_id):
    recibida = if_match(True)
    with transaccion(f"admin:examen:{examen_id}") as db:
        _comprobar_examen(db, examen_id, recibida)
        db.sp("laboratorio.sp_guardar_parametro_examen", tipo_examen_id=examen_id, parametro_id=parametro_id, **_parametro(d))
        return _examen(examen_id, db=db)


@blp.route("/examenes/<int:examen_id>/parametros/<int:parametro_id>", methods=["DELETE"])
@requiere("ADMIN", permiso=_PERMISO)
def eliminar_parametro(examen_id, parametro_id):
    """Elimina un parámetro sin resultados registrados (409 si ya se usó)."""
    recibida = if_match(True)
    with transaccion(f"admin:examen:{examen_id}") as db:
        _comprobar_examen(db, examen_id, recibida)
        db.sp("laboratorio.sp_eliminar_parametro_examen", tipo_examen_id=examen_id, parametro_id=parametro_id)
        return _examen(examen_id, db=db)
