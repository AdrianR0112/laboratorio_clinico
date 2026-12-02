"""Prueba de concurrencia: N clientes reservan SIMULTÁNEAMENTE la misma franja horaria.

Uso: python scripts/prueba_concurrencia.py [URL_BASE] [N]
Resultado esperado: exactamente una reserva exitosa (201) para el médico elegido y el resto 409,
sin doble reserva del mismo médico y horario.
"""
import statistics
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import requests

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000").rstrip("/")
N = int(sys.argv[2]) if len(sys.argv) > 2 else 20


def main():
    token = requests.post(f"{BASE}/api/auth/login", json={"email": "admin@bioandes.test", "password": "Lab2026*"},
                          timeout=30).json()["access_token"]
    mid = requests.get(f"{BASE}/api/citas/medicos", timeout=30).json()[0]["medico_id"]
    franjas = requests.get(f"{BASE}/api/citas/franjas", params={"medico_id": mid}, timeout=30).json()["franjas"]
    franja = franjas[-1]
    libres = franja["cupos_libres"]
    print(f"Franja {franja['franja_id']} ({franja['fecha']} {franja['hora_inicio']}): médico {mid}, "
          f"cupos libres {libres}. Lanzando {N} reservas simultáneas (pacientes distintos)...")

    barrera = threading.Barrier(N)
    sesion = requests.Session()
    sesion.mount("http://", requests.adapters.HTTPAdapter(pool_maxsize=N))

    def reservar(paciente_id):
        barrera.wait()                     # todas las peticiones salen a la vez
        t0 = time.perf_counter()
        r = sesion.post(f"{BASE}/api/citas", json={"medico_id": mid, "franja_id": franja["franja_id"], "paciente_id": paciente_id,
                                                   "motivo": "Prueba de concurrencia"},
                        headers={"Authorization": f"Bearer {token}"}, timeout=60)
        return r.status_code, (time.perf_counter() - t0) * 1000, r.headers.get("X-Instance"), r.json().get("codigo")

    with ThreadPoolExecutor(max_workers=N) as ex:
        resultados = list(ex.map(reservar, range(1, N + 1)))

    exitos = [r for r in resultados if r[0] == 201]
    conflictos = [r for r in resultados if r[0] == 409]
    otros = [r for r in resultados if r[0] not in (201, 409)]
    tiempos = [r[1] for r in resultados]
    print(f"  201 Created : {len(exitos)}")
    print(f"  409 Conflict: {len(conflictos)}  {sorted({r[3] for r in conflictos})}")
    print(f"  Otros       : {len(otros)} {[r[0] for r in otros]}")
    print(f"  Tiempo de respuesta ms: min {min(tiempos):.0f} | media {statistics.mean(tiempos):.0f} | "
          f"p95 {sorted(tiempos)[int(len(tiempos) * 0.95) - 1]:.0f} | max {max(tiempos):.0f}")

    final = next((f for f in requests.get(f"{BASE}/api/citas/franjas", params={"medico_id": mid}, timeout=30).json()["franjas"]
                  if f["franja_id"] == franja["franja_id"]), None)
    print(f"  Horario disponible para el médico al final: {final is not None}")
    correcto = len(exitos) == libres == 1 and not otros and final is None
    print("RESULTADO:", "CORRECTO - sin sobreventa" if correcto else "INCONSISTENCIA DETECTADA")
    sys.exit(0 if correcto else 1)


if __name__ == "__main__":
    main()
