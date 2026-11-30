"""Servicio de notificaciones por correo con Resend (https://resend.com).

Toma lotes de la cola notificaciones.notificaciones (sp_obtener_pendientes usa READPAST, por lo
que existe una toma atómica). El bloqueo de sesión coordina los lotes entre API y worker;
sustituye las variables {{...}} de la plantilla y marca el resultado.
"""
import html
import json
import logging
import re

import requests

from ..db.concurrencia import sesion_bloqueada

log = logging.getLogger("api.correo")
_RE_VAR = re.compile(r"\{\{\s*(\w+)\s*\}\}")
# TLD reservados (RFC 2606/6761): nunca son direcciones reales
_TLD_NO_ENTREGABLES = {"test", "example", "invalid", "localhost", "local"}


def _render(texto: str, variables: dict, escapar: bool) -> str:
    def rep(m):
        v = variables.get(m.group(1), "")
        v = "" if v is None else str(v)
        return html.escape(v) if escapar else v
    return _RE_VAR.sub(rep, texto)


def procesar_cola(db, api_key: str, remitente: str, lote: int = 20) -> dict:
    """Usa los SP originales; API y worker comparten un bloqueo temporal de sesión."""
    if not api_key or not remitente:
        return {"procesadas": 0, "enviadas": 0, "fallidas": 0, "motivo": "Resend no configurado"}
    with sesion_bloqueada("admin:notificaciones:procesar", base=db) as conexion:
        if conexion is None:
            return {"procesadas": 0, "enviadas": 0, "fallidas": 0, "motivo": "Procesamiento ocupado"}
        return _procesar_lote(conexion, api_key, remitente, lote)


def _procesar_lote(db, api_key, remitente, lote):
    pendientes = db.sp("notificaciones.sp_obtener_pendientes", lote=lote)
    enviadas = fallidas = 0
    for n in pendientes:
        dominio = n["email_destino"].rsplit("@", 1)[-1].lower()
        if dominio.rsplit(".", 1)[-1] in _TLD_NO_ENTREGABLES:
            db.sp("notificaciones.sp_marcar_fallida", notificacion_id=n["id"], max_intentos=1,
                  error=f"Dominio reservado no entregable ({dominio}); no se envió.")
            fallidas += 1
            continue
        # Capturar fallos HTTP/renderizado, pero no convertir un fallo de BD al
        # confirmar el envío en un segundo UPDATE contradictorio de 'fallida'.
        try:
            variables = json.loads(n["variables_json"] or "{}")
            cuerpo = {"from": remitente, "to": [n["email_destino"]],
                      "subject": _render(n["asunto"], variables, escapar=False),
                      "html": _render(n["cuerpo_html"], variables, escapar=True),
                      "tags": [{"name": "plantilla", "value": n["plantilla"]}]}
            r = requests.post("https://api.resend.com/emails", json=cuerpo, timeout=15,
                              headers={"Authorization": f"Bearer {api_key}",
                                       "Idempotency-Key": f"notificacion-{n['id']}"})
            enviado = r.status_code in (200, 201)
            message_id = r.json().get("id") if enviado else None
            error = None if enviado else f"Resend HTTP {r.status_code}: {r.text[:500]}"
        except Exception as exc:
            log.warning("Fallo enviando notificación %s: %s", n["id"], exc)
            enviado, message_id, error = False, None, str(exc)[:900]
        if enviado:
            db.sp("notificaciones.sp_marcar_enviada", notificacion_id=n["id"], proveedor_message_id=message_id)
            enviadas += 1
        else:
            db.sp("notificaciones.sp_marcar_fallida", notificacion_id=n["id"], error=error)
            fallidas += 1
    return {"procesadas": len(pendientes), "enviadas": enviadas, "fallidas": fallidas}
