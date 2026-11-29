"""Acceso a Azure SQL (base principal) mediante pyodbc.

- Una conexión por hilo (gunicorn gthread), reutilizada entre peticiones.
- En cada petición se fija SESSION_CONTEXT (usuario_id, instancia) para la auditoría.
- Reintentos con backoff ante errores transitorios: base serverless reanudándose (40613),
  throttling (40501/4992x/1092x) y víctima de interbloqueo (1205).
- Los THROW 50xxx de los procedimientos se convierten en NegocioError (HTTP 4xx).
- Si tras los reintentos Azure sigue sin responder se abre el circuit breaker (modo contingencia).
"""
import logging
import re
import threading
import time

import pyodbc

from ..errors import AzureNoDisponible, NegocioError
from .disponibilidad import breaker

log = logging.getLogger("api.azure")

_cfg: dict = {}
_local = threading.local()

# Errores transitorios en los que es seguro reintentar (la operación no se aplicó)
_TRANSITORIOS = {40613, 40197, 40501, 49918, 49919, 49920, 10928, 10929, 10053, 10054, 10060, 233, 64, 1205}
# Estados ODBC de fallo de comunicación / conexión
_ESTADOS_CONEXION = {"08S01", "08001", "08004", "HYT00", "HYT01", "01000"}
_RE_MSG = re.compile(r"\[SQL Server\](.*?)\s*\((\d+)\)\s*\(SQL", re.S)
_RE_NUM = re.compile(r"\((\d{2,6})\)")


def init(config) -> None:
    get = config.get if isinstance(config, dict) else (lambda k, d=None: getattr(config, k, d))
    _cfg.update(
        cadena=(f"Driver={{{get('DB_DRIVER')}}};Server=tcp:{get('DB_SERVER')},1433;Database={get('DB_DATABASE')};"
                f"Uid={get('DB_USER')};Pwd={{{get('DB_PASS')}}};Encrypt=yes;TrustServerCertificate=no;"
                f"Connection Timeout={get('DB_LOGIN_TIMEOUT', 15)};"),
        login_timeout=int(get("DB_LOGIN_TIMEOUT", 15)),
        query_timeout=int(get("DB_QUERY_TIMEOUT", 30)),
        reintentos=int(get("DB_MAX_REINTENTOS", 3)),
        instancia=get("INSTANCE_NAME", "api"),
    )
    breaker.segundos_abierto = int(get("CIRCUITO_ABIERTO_SEG", 30))


# --------------------------------------------------------------------------- conexión
def _conectar() -> pyodbc.Connection:
    conn = pyodbc.connect(_cfg["cadena"], autocommit=True, timeout=_cfg["login_timeout"])
    conn.timeout = _cfg["query_timeout"]
    return conn


def _conexion() -> pyodbc.Connection:
    conn = getattr(_local, "conn", None)
    if conn is None:
        conn = _conectar()
        _local.conn = conn
        _local.contexto = None
    return conn


def _descartar() -> None:
    conn = getattr(_local, "conn", None)
    _local.conn = None
    _local.contexto = None
    if conn is not None:
        try:
            conn.close()
        except Exception:  # noqa: BLE001
            pass


def _fijar_contexto(cur, usuario_id) -> None:
    clave = (str(usuario_id) if usuario_id is not None else None, _cfg["instancia"])
    if getattr(_local, "contexto", None) == clave:
        return
    cur.execute("EXEC sys.sp_set_session_context @key=N'usuario_id', @value=?; "
                "EXEC sys.sp_set_session_context @key=N'instancia', @value=?;", clave[0], clave[1])
    _local.contexto = clave


def _usuario_actual():
    try:
        from flask import g, has_request_context
        if has_request_context():
            return getattr(g, "usuario_id", None)
    except Exception:  # noqa: BLE001
        pass
    return getattr(_local, "usuario_worker", None)


# --------------------------------------------------------------------------- utilidades de error
def numero_error(e: pyodbc.Error) -> int | None:
    texto = " ".join(str(a) for a in e.args)
    m = _RE_MSG.search(texto)
    if m:
        return int(m.group(2))
    nums = _RE_NUM.findall(texto)
    return int(nums[-1]) if nums else None


def mensaje_error(e: pyodbc.Error) -> str:
    texto = " ".join(str(a) for a in e.args)
    m = _RE_MSG.search(texto)
    return m.group(1).strip() if m else texto


def _leer(cur) -> list[dict]:
    """Devuelve el primer conjunto de resultados y consume el resto (para que afloren errores)."""
    filas: list[dict] = []
    obtenido = False
    while True:
        if cur.description is not None and not obtenido:
            cols = [c[0] for c in cur.description]
            filas = [dict(zip(cols, f)) for f in cur.fetchall()]
            obtenido = True
        if not cur.nextset():
            break
    return filas


# --------------------------------------------------------------------------- ejecución
def ejecutar(sql: str, params: tuple | list = (), idempotente: bool = True) -> list[dict]:
    """Ejecuta SQL parametrizado y devuelve el primer conjunto de filas como dicts.

    idempotente=False (procedimientos que escriben): ante una caída de comunicación a mitad
    de la ejecución NO se reintenta (no se sabe si se aplicó); sí se reintenta si el error
    ocurrió al conectar o si fue víctima de interbloqueo (la transacción se revirtió).
    """
    if breaker.abierto():
        raise AzureNoDisponible()

    ultimo = None
    for intento in range(1, _cfg["reintentos"] + 1):
        conectado = False
        try:
            conn = _conexion()
            conectado = True
            cur = conn.cursor()
            _fijar_contexto(cur, _usuario_actual())
            cur.execute(sql, params)
            filas = _leer(cur)
            cur.close()
            caido = breaker.exito()
            if caido:
                _registrar_recuperacion(caido)
            return filas
        except pyodbc.Error as e:
            num = numero_error(e)
            estado = e.args[0] if e.args else ""
            if num is not None and 50000 <= num < 51000:
                raise NegocioError(num, mensaje_error(e)) from None
            transitorio = num in _TRANSITORIOS or estado in _ESTADOS_CONEXION or isinstance(e, pyodbc.OperationalError)
            if not transitorio:
                raise
            _descartar()
            ultimo = f"{estado} {num}: {mensaje_error(e)[:200]}"
            seguro = (not conectado) or idempotente or num in (1205, 40613, 40501, 49918, 49919, 49920)
            log.warning("Error transitorio Azure SQL (intento %s/%s, reintentable=%s): %s",
                        intento, _cfg["reintentos"], seguro, ultimo)
            if not seguro:
                break
            time.sleep(min(0.5 * (2 ** (intento - 1)), 4))
    breaker.fallo(ultimo or "sin respuesta")
    raise AzureNoDisponible()


def sp(procedimiento: str, /, **params) -> list[dict]:
    """Ejecuta un procedimiento almacenado con parámetros nombrados (escritura, no idempotente).
    El nombre es solo posicional para que los parámetros del SP puedan llamarse como cualquier columna (p. ej. @nombre)."""
    return sp_lectura(procedimiento, _idempotente=False, **params)


def sp_lectura(procedimiento: str, /, _idempotente: bool = True, **params) -> list[dict]:
    if not re.fullmatch(r"[A-Za-z_]+\.[A-Za-z_]+", procedimiento):
        raise ValueError("Nombre de procedimiento inválido")
    # NULL se escribe literal: pyodbc envía None como VARCHAR y SQL Server no lo convierte a BINARY implícitamente
    asignaciones = ", ".join(f"@{k}=NULL" if v is None else f"@{k}=?" for k, v in params.items())
    valores = tuple(v for v in params.values() if v is not None)
    return ejecutar(f"EXEC {procedimiento} {asignaciones}", valores, idempotente=_idempotente)


def uno(sql: str, *params) -> dict | None:
    filas = ejecutar(sql, params)
    return filas[0] if filas else None


def consulta(sql: str, *params) -> list[dict]:
    return ejecutar(sql, params)


def ping() -> dict:
    """Verificación de disponibilidad (ignora el circuito abierto para poder detectar recuperación)."""
    t0 = time.perf_counter()
    try:
        conn = _conexion()
        cur = conn.cursor()
        cur.execute("EXEC dbo.sp_health_check")
        fila = _leer(cur)[0]
        caido = breaker.exito()
        if caido:
            _registrar_recuperacion(caido)
        fila["latencia_ms"] = round((time.perf_counter() - t0) * 1000, 1)
        return fila
    except pyodbc.Error as e:
        _descartar()
        breaker.fallo(mensaje_error(e)[:200])
        return {"estado": "DOWN", "error": mensaje_error(e)[:200],
                "latencia_ms": round((time.perf_counter() - t0) * 1000, 1)}


def registrar_log(nivel: str, mensaje: str, **kw) -> None:
    """Persiste un evento en auditoria.log_eventos (best effort)."""
    if breaker.abierto():
        return
    try:
        sp_lectura("auditoria.sp_registrar_log", _idempotente=False, nivel=nivel, origen=_cfg.get("instancia", "api"),
                   mensaje=mensaje[:1000], endpoint=kw.get("endpoint"), metodo_http=kw.get("metodo"),
                   status_code=kw.get("status"), duracion_ms=kw.get("duracion_ms"), usuario_id=kw.get("usuario_id"),
                   correlation_id=kw.get("correlation_id"), detalle=kw.get("detalle"))
    except Exception as e:  # noqa: BLE001
        log.debug("No se pudo registrar log en BD: %s", e)


def _registrar_recuperacion(caido) -> None:
    try:
        sp_lectura("auditoria.sp_registrar_health", _idempotente=False, componente="AZURE_SQL", estado="RECOVERED",
                   detalle=f"Recuperado; caído desde {caido.isoformat()}", reportado_por=_cfg["instancia"])
        sp_lectura("auditoria.sp_registrar_log", _idempotente=False, nivel="WARNING", origen=_cfg["instancia"],
                   mensaje="RECUPERACION_AZURE: la base principal volvió a estar disponible",
                   detalle=f"caido_desde={caido.isoformat()}")
    except Exception:  # noqa: BLE001
        pass
