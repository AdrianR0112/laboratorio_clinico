"""Repositorio de SOLO LECTURA sobre Supabase (PostgreSQL) usado cuando Azure SQL no responde.

Se conecta con el rol api_contingencia (sesión read-only por defecto). Si SUPABASE_DSN no
está configurado, cualquier intento devuelve 503 indicando que la contingencia no está activa.
"""
import logging

from ..errors import ApiError

log = logging.getLogger("api.contingencia")
_dsn = ""


def init(config) -> None:
    global _dsn
    _dsn = config.get("SUPABASE_DSN", "") if isinstance(config, dict) else getattr(config, "SUPABASE_DSN", "")


def configurada() -> bool:
    return bool(_dsn)


def _consulta(sql: str, params: tuple = ()) -> list[dict]:
    if not _dsn:
        raise ApiError(503, "La base principal no está disponible y la base de contingencia (Supabase) "
                            "no está configurada.", "CONTINGENCIA_NO_CONFIGURADA")
    import psycopg
    from psycopg.rows import dict_row
    try:
        with psycopg.connect(_dsn, connect_timeout=5, row_factory=dict_row, autocommit=True) as conn:
            conn.read_only = True
            with conn.cursor() as cur:
                cur.execute(sql, params)
                return cur.fetchall()
    except psycopg.Error as e:
        log.error("Error en Supabase: %s", e)
        raise ApiError(503, "Ni la base principal ni la base de contingencia están disponibles.",
                       "SIN_BASES_DISPONIBLES") from None


def ping() -> dict:
    if not _dsn:
        return {"estado": "NO_CONFIGURADA"}
    try:
        fila = _consulta("SELECT now() AS hora, (SELECT COUNT(*) FROM contingencia.resultados_r) AS resultados")[0]
        return {"estado": "UP", **fila}
    except ApiError as e:
        return {"estado": "DOWN", "error": e.mensaje}


# --------------------------------------------------------------------------- consultas permitidas
def info_laboratorio() -> dict | None:
    filas = _consulta("SELECT id_origen AS id, nombre, ruc, direccion, telefono, email, horario_texto, descripcion, "
                      "sitio_web FROM contingencia.info_laboratorio_r ORDER BY id_origen LIMIT 1")
    return filas[0] if filas else None


def examenes(categoria: str | None = None) -> list[dict]:
    sql = ("SELECT id_origen AS id, codigo, nombre, categoria, descripcion, precio, tipo_muestra, requiere_ayuno, "
           "preparacion, tiempo_entrega_horas, parametros FROM contingencia.tipos_examen_r WHERE activo")
    if categoria:
        return _consulta(sql + " AND categoria = %s ORDER BY categoria, nombre", (categoria,))
    return _consulta(sql + " ORDER BY categoria, nombre")


def resultados_paciente(paciente_id: int) -> list[dict]:
    return _consulta("SELECT * FROM contingencia.fn_resultados_por_paciente(%s)", (paciente_id,))


def resultados_por_cedula(cedula: str) -> list[dict]:
    return _consulta("SELECT * FROM contingencia.fn_resultados_por_cedula(%s)", (cedula,))


def resultado(resultado_id: int) -> dict | None:
    filas = _consulta(
        "SELECT r.*, COALESCE((SELECT jsonb_agg(to_jsonb(v) - 'resultado_id' ORDER BY v.orden) "
        "FROM contingencia.resultado_valores_r v WHERE v.resultado_id = r.id_origen), '[]'::jsonb) AS valores "
        "FROM contingencia.resultados_r r WHERE r.id_origen = %s AND r.estado IN ('PUBLICADO','CORREGIDO')",
        (resultado_id,))
    return filas[0] if filas else None


def citas_paciente(paciente_id: int) -> list[dict]:
    return _consulta("SELECT id_origen AS cita_id, codigo, fecha, hora_inicio, hora_fin, estado, motivo, canal, "
                     "medico_id, medico_nombre AS medico, especialidad "
                     "FROM contingencia.citas_r WHERE paciente_id = %s ORDER BY fecha DESC, hora_inicio DESC",
                     (paciente_id,))


def tratamientos_paciente(paciente_id: int) -> list[dict]:
    return _consulta("SELECT id_origen AS tratamiento_id, diagnostico, cie10, descripcion, fecha_inicio, fecha_fin, "
                     "estado, medico_nombre, especialidad, indicaciones, seguimientos "
                     "FROM contingencia.tratamientos_r WHERE paciente_id = %s ORDER BY fecha_inicio DESC",
                     (paciente_id,))
