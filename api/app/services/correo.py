"""Servicio de notificaciones por correo con Resend (https://resend.com).

Toma lotes de la cola notificaciones.notificaciones (sp_obtener_pendientes usa READPAST, por lo
que varias instancias/workers pueden procesar en paralelo sin enviar dos veces el mismo correo),
sustituye las variables {{...}} de la plantilla y marca el resultado.
"""
import html
import json
import logging
import re

import requests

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
    """db: módulo app.db.azure (ya inicializado). Devuelve conteos del lote."""
    if not api_key or not remitente:
        return {"procesadas": 0, "enviadas": 0, "fallidas": 0, "motivo": "Resend no configurado"}
    pendientes = db.sp("notificaciones.sp_obtener_pendientes", lote=lote)
    enviadas = fallidas = 0
    for n in pendientes:
        dominio = n["email_destino"].rsplit("@", 1)[-1].lower()
        if dominio.rsplit(".", 1)[-1] in _TLD_NO_ENTREGABLES:
            # Correos de datos sintéticos: no se envían (evita rebotes que dañan la reputación del dominio)
            db.sp("notificaciones.sp_marcar_fallida", notificacion_id=n["id"], max_intentos=1,
                  error=f"Dominio reservado no entregable ({dominio}); no se envió.")
            fallidas += 1
            continue
        try:
            variables = json.loads(n["variables_json"] or "{}")
            cuerpo = {"from": remitente, "to": [n["email_destino"]],
                      "subject": _render(n["asunto"], variables, escapar=False),
                      "html": _render(n["cuerpo_html"], variables, escapar=True),
                      "tags": [{"name": "plantilla", "value": n["plantilla"]}]}
            r = requests.post("https://api.resend.com/emails", json=cuerpo, timeout=15,
                              headers={"Authorization": f"Bearer {api_key}",
                                       "Idempotency-Key": f"notificacion-{n['id']}"})
            if r.status_code in (200, 201):
                db.sp("notificaciones.sp_marcar_enviada", notificacion_id=n["id"],
                      proveedor_message_id=r.json().get("id"))
                enviadas += 1
            else:
                db.sp("notificaciones.sp_marcar_fallida", notificacion_id=n["id"],
                      error=f"Resend HTTP {r.status_code}: {r.text[:500]}")
                fallidas += 1
        except Exception as e:  # noqa: BLE001
            log.warning("Fallo enviando notificación %s: %s", n["id"], e)
            db.sp("notificaciones.sp_marcar_fallida", notificacion_id=n["id"], error=str(e)[:900])
            fallidas += 1
    return {"procesadas": len(pendientes), "enviadas": enviadas, "fallidas": fallidas}
