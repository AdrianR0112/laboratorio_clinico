"""Bloqueos temporales de SQL Server, sin objetos nuevos ni migraciones.

Cada ámbito usa una conexión propia. No reconecta ni reintenta escrituras dentro
del ámbito: perder la conexión implica perder el bloqueo y abortar la operación.
"""
from contextlib import contextmanager
import logging
import re

import pyodbc

from . import azure
from ..errors import ApiError, AzureNoDisponible, NegocioError

log = logging.getLogger("api.concurrencia")


class Conexion:
    """Consultas y procedimientos sobre la misma sesión ODBC."""
    def __init__(self, conn):
        self.conn = conn

    def consulta(self, sql, *params):
        cur = self.conn.cursor()
        try:
            cur.execute(sql, params)
            return azure._leer(cur)
        finally:
            cur.close()

    def uno(self, sql, *params):
        filas = self.consulta(sql, *params)
        return filas[0] if filas else None

    def sp(self, procedimiento, /, **params):
        if not re.fullmatch(r"[A-Za-z_]+\.[A-Za-z_]+", procedimiento):
            raise ValueError("Nombre de procedimiento inválido")
        if any(not re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*", k) for k in params):
            raise ValueError("Nombre de parámetro inválido")
        asignaciones = ", ".join(f"@{k}=NULL" if v is None else f"@{k}=?" for k, v in params.items())
        return self.consulta(f"EXEC {procedimiento} {asignaciones}", *(v for v in params.values() if v is not None))


def _conexion_dedicada(base):
    # Deshabilitar también la reconexión transparente del driver ODBC: una
    # conexión nueva no conservaría necesariamente el bloqueo adquirido.
    conn = pyodbc.connect(base._cfg["cadena"] + "ConnectRetryCount=0;",
                          autocommit=True, timeout=base._cfg["login_timeout"])
    conn.timeout = base._cfg["query_timeout"]
    return conn


@contextmanager
def _sesion(base=azure):
    if base.breaker.abierto():
        raise AzureNoDisponible()
    conn = None
    try:
        conn = _conexion_dedicada(base)
        db = Conexion(conn)
        # Esta conexión es nueva: fijar contexto siempre, sin usar la caché por hilo.
        uid = base._usuario_actual()
        db.consulta("EXEC sys.sp_set_session_context @key=N'usuario_id', @value=?; "
                    "EXEC sys.sp_set_session_context @key=N'instancia', @value=?;",
                    str(uid) if uid is not None else None, base._cfg.get("instancia", "api"))
        yield db
        base.breaker.exito()
    except pyodbc.Error as exc:
        num = base.numero_error(exc)
        if num is not None and 50000 <= num < 51000:
            raise NegocioError(num, base.mensaje_error(exc)) from None
        if num == 1205:
            raise ApiError(409, "La operación coincidió con otra transacción. Consulte de nuevo antes de repetirla.",
                           "OPERACION_EN_CONFLICTO") from None
        estado = exc.args[0] if exc.args else ""
        if num in base._TRANSITORIOS or estado in base._ESTADOS_CONEXION or isinstance(exc, pyodbc.OperationalError):
            base.breaker.fallo(f"{estado} {num}")
            raise AzureNoDisponible() from None
        raise
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                log.warning("No se pudo cerrar una conexión de concurrencia.")


def _tomar(db, recurso, propietario, modo, espera):
    if not recurso or len(recurso) > 255 or modo not in ("Shared", "Exclusive"):
        raise ValueError("Bloqueo inválido")
    fila = db.uno("DECLARE @r INT; EXEC @r = sys.sp_getapplock "
                  "@Resource=?, @LockMode=?, @LockOwner=?, @LockTimeout=?, @DbPrincipal=N'public'; "
                  "SELECT @r AS resultado;", recurso, modo, propietario, espera)
    codigo = fila["resultado"] if fila else -999
    if codigo == -1 and espera == 0:
        return False
    if codigo in (-1, -2, -3):
        raise ApiError(409, "Otra operación está usando estos datos. Consulte de nuevo antes de intentar otra vez.",
                       "OPERACION_EN_CURSO")
    if codigo < 0:
        raise ApiError(503, "No se pudo obtener el bloqueo de concurrencia.", "BLOQUEO_NO_DISPONIBLE")
    return True


@contextmanager
def transaccion(recurso, *, modo="Exclusive"):
    """Lectura, comprobación de versión y cambios atómicos en la misma conexión."""
    with _sesion() as db:
        try:
            db.consulta("SET XACT_ABORT ON; BEGIN TRANSACTION;")
            _tomar(db, recurso, "Transaction", modo, 5000)
            yield db
            db.consulta("COMMIT TRANSACTION;")
        except BaseException:
            try:
                # Un SP puede haber revertido ya la transacción exterior.
                db.consulta("IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;")
            except Exception:
                log.warning("No se pudo confirmar la reversión; se cierra la conexión.")
            raise


@contextmanager
def sesion_bloqueada(recurso, *, base=azure):
    """Exclusión entre API/workers, sin mantener transacciones durante el envío HTTP.

    Si otro proceso tiene el bloqueo, devuelve None. Los procedimientos del lote
    usan esta misma conexión: nunca se continúa con una conexión nueva sin bloqueo.
    """
    with _sesion(base) as db:
        tomado = _tomar(db, recurso, "Session", "Exclusive", 0)
        try:
            yield db if tomado else None
        finally:
            if tomado:
                r = db.uno("DECLARE @r INT; EXEC @r = sys.sp_releaseapplock "
                           "@Resource=?, @LockOwner=N'Session', @DbPrincipal=N'public'; "
                           "SELECT @r AS resultado;", recurso)
                if not r or r["resultado"] < 0:
                    raise ApiError(503, "No se pudo liberar el bloqueo del procesamiento.", "BLOQUEO_NO_DISPONIBLE")
