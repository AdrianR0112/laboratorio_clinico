"""Prueba de humo end-to-end del flujo completo del laboratorio contra la API desplegada.

Uso:  python scripts/smoke_test.py [URL_BASE]      (por defecto http://127.0.0.1:8000)
Flujo: registro paciente -> login -> franjas -> cita -> solicitud -> pago (rechazado y aprobado)
       -> muestra -> resultado -> validación -> PDF -> observación + tratamiento + seguimiento
       + casos negativos (401, 403, 404, 409, 422, idempotencia).
"""
import random
import sys
import time
import uuid

import requests

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000").rstrip("/")
PWD_SEED = "Lab2026*"
ok_count = 0


def paso(nombre, cond, extra=""):
    global ok_count
    if not cond:
        print(f"  ✘ {nombre} {extra}")
        raise SystemExit(1)
    ok_count += 1
    print(f"  ✔ {nombre} {extra}")


def req(metodo, ruta, token=None, esperado=None, **kw):
    h = kw.pop("headers", {})
    if token:
        h["Authorization"] = f"Bearer {token}"
    r = requests.request(metodo, BASE + ruta, headers=h, timeout=60, **kw)
    if esperado is not None and r.status_code != esperado:
        print(f"  ✘ {metodo} {ruta} -> {r.status_code} (esperado {esperado}): {r.text[:500]}")
        raise SystemExit(1)
    return r


def login(email, pwd=PWD_SEED):
    return req("POST", "/api/auth/login", json={"email": email, "password": pwd}, esperado=200).json()["access_token"]


def main():
    t0 = time.time()
    print(f"API: {BASE}")
    print("1. Disponibilidad")
    r = req("GET", "/health/ready", esperado=200).json()
    paso("Azure SQL UP", r["azure_sql"]["estado"] == "UP", f"({r['azure_sql'].get('latencia_ms')} ms, instancia {r['instancia']})")
    examenes = req("GET", "/api/publico/examenes", esperado=200).json()
    paso("Catálogo público", len(examenes) >= 20, f"({len(examenes)} exámenes)")

    print("2. Registro y autenticación del paciente")
    cedula = "17" + "".join(random.choices("0123456789", k=8))
    email = f"smoke.{uuid.uuid4().hex[:8]}@correo.test"
    pwd = "Paciente2026x"
    req("POST", "/api/auth/registro", esperado=422, json={"email": "malo", "password": "123"})
    paso("Validación de registro inválido -> 422", True)
    r = req("POST", "/api/auth/registro", esperado=201, json={
        "email": email, "password": pwd, "cedula": cedula, "nombres": "Prueba", "apellidos": "Humo Automatizada",
        "fecha_nacimiento": "1995-05-05", "sexo": "F", "telefono": "0991234567", "tipo_sangre": "O+"})
    paso("Registro de paciente -> 201", True, f"(paciente_id={r.json()['paciente_id']})")
    req("POST", "/api/auth/registro", esperado=409, json={
        "email": email, "password": pwd, "cedula": cedula, "nombres": "X", "apellidos": "Y",
        "fecha_nacimiento": "1995-05-05", "sexo": "F"})
    paso("Email duplicado -> 409", True)
    req("POST", "/api/auth/login", esperado=401, json={"email": email, "password": "Incorrecta1"})
    paso("Login con contraseña incorrecta -> 401", True)
    tp = login(email, pwd)
    me = req("GET", "/api/auth/me", tp, esperado=200).json()
    paso("Login + /me", me["paciente_id"] is not None, f"(roles={me['roles']})")
    req("GET", "/api/auth/me", esperado=401)
    paso("Sin token -> 401", True)
    req("GET", "/api/admin/dashboard", tp, esperado=403)
    paso("Paciente en endpoint de admin -> 403", True)

    print("3. Cita (control de concurrencia en BD)")
    medicos = req("GET", "/api/citas/medicos", esperado=200).json()
    mid = medicos[0]["medico_id"]
    franjas = req("GET", f"/api/citas/franjas?medico_id={mid}", esperado=200).json()["franjas"]
    franja = franjas[len(franjas) // 2]
    r = req("POST", "/api/citas", tp, esperado=201, json={"medico_id": mid, "franja_id": franja["franja_id"], "motivo": "Prueba de humo"})
    cita = r.json()
    paso("Reserva de cita -> 201", r.headers.get("ETag") is not None, f"({cita['codigo']}, ETag {r.headers['ETag']})")
    req("POST", "/api/citas", tp, esperado=409, json={"medico_id": mid, "franja_id": franja["franja_id"]})
    paso("Doble reserva misma franja -> 409", True)

    print("4. Solicitud de exámenes y pago")
    ids = [e["id"] for e in examenes if e["codigo"] in ("HEM-001", "BIO-001")]
    sol = req("POST", "/api/solicitudes", tp, esperado=201,
              json={"examenes": ids}).json()
    paso("Solicitud creada", sol["estado"] == "PENDIENTE_PAGO", f"({sol['codigo']}, total ${sol['total']})")
    metodos = req("GET", "/api/pagos/metodos", tp, esperado=200).json()
    metodo_paypal = next((m["codigo"] for m in metodos if m["codigo"] == "PAYPAL_SANDBOX"), None)
    paso("Método PayPal Sandbox habilitado", metodo_paypal is not None, f"({metodo_paypal})")
    if metodo_paypal is None:
        raise RuntimeError("PAYPAL_SANDBOX no está activo en la base de datos")
    req("POST", "/api/pagos", tp, esperado=400,
        json={"solicitud_id": sol["solicitud_id"], "metodo": metodo_paypal})
    paso("Pago sin Idempotency-Key -> 400", True)
    clave = uuid.uuid4().hex
    p1 = req("POST", "/api/pagos", tp, esperado=201, headers={"Idempotency-Key": clave},
             json={"solicitud_id": sol["solicitud_id"], "metodo": metodo_paypal}).json()
    p1b = req("POST", "/api/pagos", tp, esperado=200, headers={"Idempotency-Key": clave},
              json={"solicitud_id": sol["solicitud_id"], "metodo": metodo_paypal}).json()
    paso("Idempotencia: mismo Idempotency-Key devuelve el mismo pago", p1["pago"]["pago_id"] == p1b["pago"]["pago_id"],
         f"({p1['pago']['codigo']}, {p1['pago']['estado']})")
    url = (p1["checkout"] or {}).get("url") or ""
    paso("Orden PayPal Sandbox creada", p1["pago"]["estado"] == "PROCESANDO" and "sandbox.paypal.com" in url,
         f"(orden {p1['pago']['referencia_externa']})")
    e = req("GET", f"/api/pagos/{p1['pago']['pago_id']}/estado", tp, esperado=200).json()
    paso("Polling: orden sin aprobar sigue PROCESANDO", e["estado"] == "PROCESANDO")
    r = req("GET", f"/api/pagos/paypal/cancelado?token={p1['pago']['referencia_externa']}", allow_redirects=False)
    e = req("GET", f"/api/pagos/{p1['pago']['pago_id']}", tp, esperado=200).json()
    paso("Cancelación en PayPal -> RECHAZADO y regreso al portal",
         r.status_code == 302 and "pago=cancelado" in r.headers.get("Location", "") and e["estado"] == "RECHAZADO",
         f"({e['motivo_rechazo']})")
    req("POST", "/api/pagos", tp, esperado=422, headers={"Idempotency-Key": uuid.uuid4().hex},
        json={"solicitud_id": sol["solicitud_id"], "metodo": "STRIPE_TEST"})
    paso("Método de pago eliminado (Stripe) -> 422", True)
    req("POST", "/api/pagos", tp, esperado=422, headers={"Idempotency-Key": uuid.uuid4().hex},
        json={"solicitud_id": sol["solicitud_id"], "metodo": "EFECTIVO"})
    paso("Efectivo solo en ventanilla -> 422 para el paciente", True)
    p2 = req("POST", "/api/pagos", tp, esperado=201, headers={"Idempotency-Key": uuid.uuid4().hex},
             json={"solicitud_id": sol["solicitud_id"], "metodo": "TRANSFERENCIA"}).json()
    ins = p2["checkout"]["instrucciones"]
    paso("Transferencia: datos bancarios", bool(ins.get("cuenta")) and ins.get("referencia") == p2["pago"]["codigo"],
         f"({ins['banco']} {ins['cuenta']})")
    r = req("POST", f"/api/pagos/{p2['pago']['pago_id']}/comprobante", tp, esperado=200,
            json={"numero": f"TRX-{uuid.uuid4().hex[:8]}", "banco_origen": "Banco de Pruebas"}).json()
    paso("Comprobante reportado -> PROCESANDO", r["estado"] == "PROCESANDO", f"({r['referencia_externa']})")
    req("POST", f"/api/pagos/{p2['pago']['pago_id']}/confirmar-manual", tp, esperado=403, json={"aprobado": True})
    paso("El paciente no puede confirmar su propio pago -> 403", True)
    tlp = login("laboratorista1@bioandes.test")
    r = req("POST", f"/api/pagos/{p2['pago']['pago_id']}/confirmar-manual", tlp, esperado=200, json={"aprobado": True}).json()
    paso("Laboratorio verifica el comprobante -> APROBADO", r["pago"]["estado"] == "APROBADO",
         f"({r['pago']['codigo']}, eventos={len(r['pago']['eventos'])})")
    req("POST", f"/api/pagos/{p2['pago']['pago_id']}/confirmar-manual", tlp, esperado=409,
        json={"aprobado": False, "motivo": "x"})
    paso("Cambio de estado sobre pago aprobado -> 409", True)
    q = req("POST", "/api/pagos", tp, esperado=409, headers={"Idempotency-Key": uuid.uuid4().hex},
            json={"solicitud_id": sol["solicitud_id"], "metodo": "QR"})
    paso("Solicitud ya pagada no admite otro pago -> 409", True)
    sol = req("GET", f"/api/solicitudes/{sol['solicitud_id']}", tp, esperado=200).json()
    paso("Solicitud PAGADA", sol["estado"] == "PAGADA")

    print("5. Laboratorio: muestra, resultado, validación")
    tl = login("laboratorista1@bioandes.test")
    resultados = []
    for e in sol["examenes"]:
        m = req("POST", f"/api/solicitudes/detalle/{e['detalle_id']}/muestra", tl, esperado=200).json()
        params = req("GET", f"/api/publico/examenes/{e['tipo_examen_id']}", esperado=200).json()["parametros"]
        valores = []
        for i, pa in enumerate(params):
            if pa["valor_min"] is not None or pa["valor_max"] is not None:
                base = pa["valor_max"] if pa["valor_max"] is not None else pa["valor_min"]
                v = base * 1.3 if i == 0 else ((pa["valor_min"] or 0) + (pa["valor_max"] or base)) / 2
                valores.append({"parametro_id": pa["id"], "valor_numerico": round(v, 2)})
            else:
                valores.append({"parametro_id": pa["id"], "valor_texto": pa["referencia_texto"]})
        r = req("POST", "/api/resultados", tl, esperado=201, json={"detalle_id": e["detalle_id"], "valores": valores,
                                                                    "conclusion": "Prueba de humo"})
        res = r.json()
        paso(f"Resultado registrado {e['codigo']}", res["estado"] == "BORRADOR", f"(muestra {m['codigo_muestra']})")
        req("POST", f"/api/resultados/{res['resultado_id']}/validar", tl, esperado=428)
        req("POST", f"/api/resultados/{res['resultado_id']}/validar", tl, esperado=409,
            headers={"If-Match": '"0000000000000001"'})
        paso("Validar sin If-Match -> 428 / con ETag obsoleto -> 409", True)
        r = req("POST", f"/api/resultados/{res['resultado_id']}/validar", tl, esperado=200,
                headers={"If-Match": r.headers["ETag"]})
        paso("Resultado publicado", r.json()["estado"] == "PUBLICADO")
        resultados.append(res["resultado_id"])
    req("GET", f"/api/resultados/{resultados[0]}", tp, esperado=200)
    req("GET", "/api/resultados/1", tp, esperado=404)
    paso("Paciente ve su resultado y no el de otro (404)", True)
    r = req("GET", f"/api/resultados/{resultados[0]}/pdf", tp, esperado=200)
    paso("Descarga PDF", r.headers["Content-Type"] == "application/pdf" and r.content[:4] == b"%PDF",
         f"({len(r.content)} bytes, sha256 {r.headers['X-Content-SHA256'][:12]}…)")

    print("6. Médico tratante")
    tm = login("medico1@bioandes.test")
    req("POST", f"/api/resultados/{resultados[0]}/observaciones", tm, esperado=201,
        json={"observacion": "Hemoglobina elevada, se solicita control."})
    tr = req("POST", "/api/tratamientos", tm, esperado=201, json={
        "paciente_id": me["paciente_id"], "solicitud_id": sol["solicitud_id"], "diagnostico": "Policitemia en estudio",
        "cie10": "D75.1", "indicaciones": [{"medicamento": "Ácido acetilsalicílico", "dosis": "100 mg",
                                           "frecuencia": "Cada 24 horas", "duracion_dias": 30}]}).json()
    paso("Tratamiento registrado", tr["estado"] == "ACTIVO", f"(id {tr['tratamiento_id']})")
    tr = req("POST", f"/api/tratamientos/{tr['tratamiento_id']}/seguimientos", tm, esperado=201,
             json={"nota": "Control a los 30 días, valores normales.", "evolucion": "ALTA"}).json()
    paso("Seguimiento con ALTA finaliza el tratamiento", tr["estado"] == "FINALIZADO")
    lista = req("GET", "/api/tratamientos", tp, esperado=200).json()
    paso("Paciente consulta sus tratamientos", lista["total"] >= 1)

    print("7. Control optimista en citas (ETag / If-Match)")
    # La segunda reserva debe ser de otro día. El control de versión no depende de registrar una llegada futura.
    f2 = next(f for f in franjas if f['fecha'] != cita['fecha'])
    r = req("POST", "/api/citas", tp, esperado=201, json={"medico_id": mid, "franja_id": f2["franja_id"]})
    c2, etag_viejo = r.json(), r.headers["ETag"]
    r = req("POST", f"/api/citas/{c2['cita_id']}/cancelar", tp, esperado=200, headers={"If-Match": etag_viejo},
            json={"motivo": "Prueba de control optimista"})
    paso("Cancelación con ETag vigente", r.json()["estado"] == "CANCELADA")
    req("POST", f"/api/citas/{c2['cita_id']}/cancelar", tp, esperado=409, headers={"If-Match": etag_viejo},
        json={"motivo": "datos desactualizados"})
    paso("Cancelación con ETag obsoleto -> 409", True)
    etag = req("GET", f"/api/citas/{c2['cita_id']}", tp, esperado=200).headers["ETag"]
    paso("La cancelación cambia la versión de la cita", etag != etag_viejo)

    print("8. Administración y trazabilidad")
    ta = login("admin@bioandes.test")
    d = req("GET", "/api/admin/dashboard", ta, esperado=200).json()
    paso("Dashboard", "ingresos_totales" in d, f"(ingresos ${d['ingresos_totales']})")
    a = req("GET", f"/api/admin/auditoria?tabla=pagos.pagos&registro_id={p2['pago']['pago_id']}", ta, esperado=200).json()
    paso("Auditoría del pago", a["total"] >= 2, f"({a['total']} cambios)")
    rep = req("GET", "/api/admin/replicacion", ta, esperado=200).json()
    paso("Estado de replicación", len(rep["resumen"]) == 2)
    print(f"\nTODO OK: {ok_count} verificaciones en {time.time() - t0:.1f} s")


if __name__ == "__main__":
    main()
