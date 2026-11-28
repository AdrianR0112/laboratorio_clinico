"""Worker de procesos en segundo plano (mismo contenedor/imagen que la API, otro comando).

Ciclo cada WORKER_INTERVALO_SEG segundos:
  1. Replicación incremental outbox -> Supabase   (si SUPABASE_DSN)
  2. Replicación incremental outbox -> MongoDB    (si MONGO_URI) + auditoría
  3. Envío de correos pendientes con Resend        (si RESEND_API_KEY)
  4. Expiración de pagos no confirmados            (cada 60 s)
Cada lote de replicación deja evidencia real en replicacion.sync_ejecuciones (y en Mongo sync_trazabilidad).
Se conecta a Azure SQL con el usuario de mínimo privilegio sync_worker.
"""
import json
import logging
import os
import signal
import socket
import sys
import time
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app.db import azure  # noqa: E402
from app.errors import AzureNoDisponible  # noqa: E402
from app.services.correo import procesar_cola  # noqa: E402

logging.basicConfig(level=logging.INFO, stream=sys.stdout,
                    format='{"ts":"%(asctime)s","nivel":"%(levelname)s","logger":"%(name)s","mensaje":"%(message)s"}')
log = logging.getLogger("worker")

CFG = {k: os.getenv(k, "") for k in ("DB_SERVER", "DB_DATABASE", "DB_DRIVER", "SUPABASE_DSN", "MONGO_URI",
                                      "MONGO_DB", "RESEND_API_KEY", "MAIL_FROM")}
CFG.update(DB_USER=os.getenv("WORKER_DB_USER", os.getenv("DB_USER", "")),
           DB_PASS=os.getenv("WORKER_DB_PASS", os.getenv("DB_PASS", "")),
           # El worker escribe en Supabase con el rol sync_writer (la API usa api_contingencia, solo lectura)
           SUPABASE_DSN=os.getenv("WORKER_SUPABASE_DSN") or CFG["SUPABASE_DSN"],
           DB_DRIVER=CFG["DB_DRIVER"] or "ODBC Driver 18 for SQL Server",
           MONGO_DB=CFG["MONGO_DB"] or "laboratorio_clinico",
           INSTANCE_NAME=os.getenv("WORKER_NAME", f"worker@{socket.gethostname()}"),
           DB_LOGIN_TIMEOUT=15, DB_QUERY_TIMEOUT=60, DB_MAX_REINTENTOS=3, CIRCUITO_ABIERTO_SEG=20)
INTERVALO = int(os.getenv("WORKER_INTERVALO_SEG", "10"))
LOTE = int(os.getenv("WORKER_LOTE", "200"))
_activo = True


def _utc(dt):
    if dt is None:
        return None
    if isinstance(dt, str):
        dt = datetime.fromisoformat(dt)
    return dt.replace(tzinfo=timezone.utc) if dt.tzinfo is None else dt


def _registrar(destino, inicio, leidos, ok, fallidos, desde, hasta, mensaje=None):
    azure.sp("replicacion.sp_registrar_ejecucion", destino=destino, inicio=inicio, fin=datetime.utcnow(),
             leidos=leidos, exitosos=ok, fallidos=fallidos, desde_outbox_id=desde, hasta_outbox_id=hasta,
             mensaje=mensaje, instancia_worker=CFG["INSTANCE_NAME"])


# --------------------------------------------------------------------------- Supabase
def replicar_supabase():
    import psycopg
    inicio = datetime.utcnow()
    filas = azure.sp("replicacion.sp_obtener_pendientes", destino="SUPABASE", lote=LOTE)
    if not filas:
        return
    ok, errores = [], []
    with psycopg.connect(CFG["SUPABASE_DSN"], connect_timeout=10, autocommit=True) as conn:
        for f in filas:
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT contingencia.fn_aplicar_evento(%s, %s, %s, %s::jsonb, %s)",
                                (f["outbox_id"], f["entidad"], f["operacion"], f["payload"],
                                 f["created_at"].isoformat()))
                ok.append(f["outbox_id"])
            except psycopg.Error as e:
                errores.append((f["outbox_id"], str(e)[:900]))
    if ok:
        azure.sp("replicacion.sp_marcar_sincronizado", destino="SUPABASE", ids_json=json.dumps(ok))
    for oid, err in errores:
        azure.sp("replicacion.sp_marcar_error", destino="SUPABASE", outbox_id=oid, error=err)
    _registrar("SUPABASE", inicio, len(filas), len(ok), len(errores), filas[0]["outbox_id"], filas[-1]["outbox_id"],
               errores[0][1] if errores else None)
    log.info("Supabase: %s eventos (%s ok, %s error)", len(filas), len(ok), len(errores))


# --------------------------------------------------------------------------- MongoDB
_mongo = None


def _db_mongo():
    global _mongo
    if _mongo is None:
        from pymongo import MongoClient
        _mongo = MongoClient(CFG["MONGO_URI"], serverSelectionTimeoutMS=8000, tz_aware=True)
    return _mongo[CFG["MONGO_DB"]]


def replicar_mongo():
    from pymongo.errors import DuplicateKeyError, PyMongoError
    db = _db_mongo()
    inicio = datetime.utcnow()
    filas = azure.sp("replicacion.sp_obtener_pendientes", destino="MONGO", lote=LOTE)
    ok, errores = [], []
    for f in filas:
        try:
            doc = json.loads(f["payload"])
            try:
                db.eventos_replicados.insert_one({
                    "outbox_id": f["outbox_id"], "entidad": f["entidad"], "entidad_id": f["entidad_id"],
                    "operacion": f["operacion"], "version_origen": f["version_origen"], "payload": doc,
                    "creado_en_origen": _utc(f["created_at"]), "replicado_en": datetime.now(timezone.utc),
                    "worker": CFG["INSTANCE_NAME"]})
            except DuplicateKeyError:
                pass  # ya replicado (idempotente por outbox_id)
            coleccion = {"RESULTADO": "resultados_documentos", "PAGO": "pagos_trazabilidad"}.get(f["entidad"])
            if coleccion:
                doc["id_origen"] = int(doc["id_origen"])
                historial = {"outbox_id": f["outbox_id"], "version_origen": f["version_origen"],
                             "estado": doc.get("estado"), "fecha": datetime.now(timezone.utc)}
                try:  # documento vigente: solo se reemplaza por una versión igual o más nueva
                    db[coleccion].update_one({"id_origen": doc["id_origen"],
                                              "version_origen": {"$lte": f["version_origen"]}},
                                             {"$set": doc, "$push": {"historial_versiones": historial}}, upsert=True)
                except DuplicateKeyError:
                    pass  # existe una versión más reciente: el evento es obsoleto
            ok.append(f["outbox_id"])
        except (PyMongoError, ValueError, KeyError) as e:
            errores.append((f["outbox_id"], str(e)[:900]))
    if filas:
        if ok:
            azure.sp("replicacion.sp_marcar_sincronizado", destino="MONGO", ids_json=json.dumps(ok))
        for oid, err in errores:
            azure.sp("replicacion.sp_marcar_error", destino="MONGO", outbox_id=oid, error=err)
        _registrar("MONGO", inicio, len(filas), len(ok), len(errores), filas[0]["outbox_id"], filas[-1]["outbox_id"],
                   errores[0][1] if errores else None)
        db.sync_trazabilidad.insert_one({"destino": "MONGO", "inicio": _utc(inicio), "fin": datetime.now(timezone.utc),
                                         "leidos": len(filas), "exitosos": len(ok), "fallidos": len(errores),
                                         "desde_outbox_id": filas[0]["outbox_id"], "hasta_outbox_id": filas[-1]["outbox_id"],
                                         "errores": [e for _, e in errores][:20]})
        log.info("Mongo: %s eventos (%s ok, %s error)", len(filas), len(ok), len(errores))

    # Auditoría (lectura incremental por id con checkpoint MONGO_AUDITORIA)
    inicio = datetime.utcnow()
    aud = azure.sp_lectura("replicacion.sp_obtener_auditoria_pendiente", lote=LOTE)
    if aud:
        docs = [{"auditoria_id": a["auditoria_id"], "tabla": a["tabla"], "registro_id": a["registro_id"],
                 "accion": a["accion"], "usuario_app": a["usuario_app"], "instancia_api": a["instancia_api"],
                 "usuario_bd": a["usuario_bd"],
                 "valores_antes": json.loads(a["valores_antes"]) if a["valores_antes"] else None,
                 "valores_despues": json.loads(a["valores_despues"]) if a["valores_despues"] else None,
                 "fecha": _utc(a["created_at"])} for a in aud]
        try:
            db.auditoria.insert_many(docs, ordered=False)
        except PyMongoError as e:  # duplicados por reintento: se ignoran
            if "E11000" not in str(e):
                raise
        azure.sp("replicacion.sp_confirmar_auditoria", hasta_id=aud[-1]["auditoria_id"])
        _registrar("MONGO_AUDITORIA", inicio, len(aud), len(aud), 0, aud[0]["auditoria_id"], aud[-1]["auditoria_id"])
        log.info("Mongo auditoría: %s registros", len(aud))


# --------------------------------------------------------------------------- bucle principal
def _detener(*_):
    global _activo
    _activo = False
    log.info("Señal recibida: deteniendo worker")


def main():
    signal.signal(signal.SIGTERM, _detener)
    signal.signal(signal.SIGINT, _detener)
    azure.init(CFG)
    log.info("Worker iniciado (%s). Supabase=%s Mongo=%s Resend=%s", CFG["INSTANCE_NAME"],
             bool(CFG["SUPABASE_DSN"]), bool(CFG["MONGO_URI"]), bool(CFG["RESEND_API_KEY"]))
    ultima_expiracion = 0.0
    while _activo:
        t0 = time.monotonic()
        tareas = []
        if CFG["SUPABASE_DSN"]:
            tareas.append(("supabase", replicar_supabase))
        if CFG["MONGO_URI"]:
            tareas.append(("mongo", replicar_mongo))
        if CFG["RESEND_API_KEY"]:
            tareas.append(("correo", lambda: _correo()))
        if time.monotonic() - ultima_expiracion >= 60:
            tareas.append(("expiracion", _expirar))
            ultima_expiracion = time.monotonic()
        for nombre, tarea in tareas:
            try:
                tarea()
            except AzureNoDisponible:
                log.warning("Azure SQL no disponible; tarea %s pospuesta", nombre)
            except Exception as e:  # noqa: BLE001
                log.error("Error en tarea %s: %s", nombre, e, exc_info=True)
        time.sleep(max(1.0, INTERVALO - (time.monotonic() - t0)))


def _correo():
    r = procesar_cola(azure, CFG["RESEND_API_KEY"], CFG["MAIL_FROM"])
    if r.get("procesadas"):
        log.info("Correo: %s", r)


def _expirar():
    r = azure.sp("pagos.sp_expirar_pagos_pendientes")
    if r and r[0]["pagos_expirados"]:
        log.info("Pagos expirados: %s", r[0]["pagos_expirados"])


if __name__ == "__main__":
    main()
