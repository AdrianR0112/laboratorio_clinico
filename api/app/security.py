"""Autorización por roles/permisos (claims del JWT), pertenencia de recursos y control optimista."""
from functools import wraps

from flask import g, request
from flask_jwt_extended import get_jwt, get_jwt_identity, verify_jwt_in_request

from .errors import ApiError

ROLES = ("PACIENTE", "LABORATORISTA", "MEDICO", "ADMIN")
PERSONAL = ("LABORATORISTA", "MEDICO", "ADMIN")


def requiere(*roles: str, permiso: str | None = None):
    """Exige JWT válido y al menos uno de los roles indicados (o el permiso). ADMIN siempre pasa."""
    def deco(fn):
        @wraps(fn)
        def envoltura(*args, **kwargs):
            verify_jwt_in_request()
            claims = get_jwt()
            g.usuario_id = int(get_jwt_identity())
            g.claims = claims
            roles_usuario = set(claims.get("roles", []))
            if "ADMIN" in roles_usuario:
                return fn(*args, **kwargs)
            permitido = (not roles and not permiso) or bool(roles_usuario.intersection(roles))
            if permiso and permiso in claims.get("permisos", []):
                permitido = True
            if not permitido:
                raise ApiError(403, "No tiene permisos para realizar esta operación.", "PROHIBIDO")
            return fn(*args, **kwargs)
        return envoltura
    return deco


def claims() -> dict:
    return getattr(g, "claims", {}) or {}


def tiene_rol(*roles: str) -> bool:
    return bool(set(claims().get("roles", [])).intersection(roles))


def es_solo_paciente() -> bool:
    """True si el usuario es paciente y no tiene ningún rol de personal."""
    r = set(claims().get("roles", []))
    return "PACIENTE" in r and not r.intersection(PERSONAL)


def paciente_id() -> int | None:
    return claims().get("paciente_id")


def medico_id() -> int:
    mid = claims().get("medico_id")
    if not mid:
        raise ApiError(403, "La operación requiere un perfil de médico.", "PERFIL_MEDICO")
    return mid


def laboratorista_id() -> int:
    lid = claims().get("laboratorista_id")
    if not lid:
        raise ApiError(403, "La operación requiere un perfil de laboratorista.", "PERFIL_LABORATORISTA")
    return lid


def verificar_pertenencia(paciente_recurso: int | None) -> None:
    """Un paciente solo puede acceder a sus propios recursos; el personal accede a todos."""
    if es_solo_paciente() and paciente_recurso != paciente_id():
        # 404 en lugar de 403 para no revelar la existencia de recursos ajenos
        raise ApiError(404, "Recurso no encontrado.", "NO_ENCONTRADO")


# --------------------------------------------------------------------------- control optimista (ETag)
def etag(row_ver: bytes | None) -> str | None:
    return f'"{row_ver.hex()}"' if row_ver else None


def if_match(obligatorio: bool = False) -> bytes | None:
    """Lee la cabecera If-Match (ETag devuelto por el GET) y la convierte a ROWVERSION."""
    valor = request.headers.get("If-Match")
    if not valor:
        if obligatorio:
            raise ApiError(428, "Se requiere la cabecera If-Match con el ETag del recurso (control de concurrencia).",
                           "PRECONDICION_REQUERIDA")
        return None
    valor = valor.strip().removeprefix("W/").strip('"')
    try:
        rv = bytes.fromhex(valor.removeprefix("0x"))
        if len(rv) != 8:
            raise ValueError
        return rv
    except ValueError:
        raise ApiError(400, "Cabecera If-Match inválida.", "IF_MATCH_INVALIDO") from None
