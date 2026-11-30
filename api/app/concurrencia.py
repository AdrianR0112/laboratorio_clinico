"""Versiones de contenido para entidades sin contador de versión administrativo."""
import hashlib
import hmac
import json
import re
from flask import request
from .errors import ApiError, NegocioError


def version(datos):
    canonico = json.dumps(datos, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return '"' + hashlib.sha256(canonico.encode("utf-8")).hexdigest() + '"'


def version_usuario(u):
    # Un login cambia ultimo_acceso, pero no invalida una edición de roles/estado.
    return version({"usuario_id": u["usuario_id"], "email": u["email"], "activo": bool(u["activo"]),
                    "roles": sorted(set(filter(None, (u.get("roles") or "").split(","))))})


def version_categoria(c):
    return version({k: c.get(k) for k in ("id", "nombre", "descripcion")})


def version_requerida():
    valor = request.headers.get("If-Match")
    if not valor:
        raise ApiError(428, "Consulte el registro antes de modificarlo.", "VERSION_REQUERIDA")
    valor = valor.strip()
    if not re.fullmatch(r'"[0-9a-f]{64}"', valor):
        raise ApiError(400, "Versión inválida. Consulte de nuevo el registro.", "VERSION_INVALIDA")
    return valor


def comprobar(recibida, actual):
    if not hmac.compare_digest(recibida, actual):
        raise NegocioError(50020, "El registro cambió desde otra sesión. Revise los datos actuales antes de guardar.")
