"""Utilidades comunes de las rutas."""
import json
from decimal import Decimal

from flask import g, jsonify

from .db import azure, contingencia
from .errors import ApiError, AzureNoDisponible


def a_json(valor) -> str:
    """json.dumps que admite Decimal/fechas (para enviar JSON a los procedimientos)."""
    def conv(o):
        if isinstance(o, Decimal):
            return float(o)
        if hasattr(o, "isoformat"):
            return o.isoformat()
        raise TypeError(type(o))
    return json.dumps(valor, default=conv, ensure_ascii=False)


def pagina(sql_base: str, params: list, orden: str, page: int, size: int) -> dict:
    """Pagina una consulta (OFFSET/FETCH) y devuelve {items, page, size, total}."""
    total = azure.uno(f"SELECT COUNT(*) AS n FROM ({sql_base}) q", *params)["n"]
    items = azure.consulta(f"{sql_base} ORDER BY {orden} OFFSET ? ROWS FETCH NEXT ? ROWS ONLY",
                           *params, (page - 1) * size, size)
    return {"items": items, "page": page, "size": size, "total": total}


def filtros(condiciones: list[tuple[str, object]]) -> tuple[str, list]:
    """Construye ' AND cond1 AND cond2' solo con los valores no nulos."""
    sql, params = "", []
    for cond, valor in condiciones:
        if valor is not None:
            sql += f" AND {cond}"
            params.append(valor)
    return sql, params


def con_contingencia(funcion_azure, funcion_supabase):
    """Ejecuta la lectura en Azure; si no está disponible, usa Supabase (solo lectura)."""
    try:
        return funcion_azure()
    except AzureNoDisponible:
        g.origen_datos = "supabase"
        return funcion_supabase()


def solo_azure():
    """Para operaciones de escritura: si Azure no está disponible se informa modo solo lectura."""
    from .errors import SoloLectura
    from .db.disponibilidad import breaker
    if breaker.abierto():
        raise SoloLectura()


def creado(cuerpo: dict, ubicacion: str | None = None):
    resp = jsonify(cuerpo)
    resp.status_code = 201
    if ubicacion:
        resp.headers["Location"] = ubicacion
    return resp


def primero(filas: list[dict], mensaje="Recurso no encontrado.") -> dict:
    if not filas:
        raise ApiError(404, mensaje, "NO_ENCONTRADO")
    return filas[0]


__all__ = ["a_json", "pagina", "filtros", "con_contingencia", "solo_azure", "creado", "primero", "contingencia"]
