"""Fase VI – Comparación del sistema CON y SIN mecanismos de protección de concurrencia.

N sesiones reservan al mismo tiempo una franja de capacidad 1:
  A) agenda.sp_reservar_cita_sin_control  (lectura sin bloqueo + escritura diferida)
  B) agenda.sp_reservar_cita              (UPDLOCK/HOLDLOCK + transacción + CHECK)

Usa una conexión con permiso sobre el procedimiento sin control (la API no lo tiene: DENY a rol_api).
Uso (dentro del contenedor):
  docker exec -e CONC_DB_USER=<admin> -e CONC_DB_PASS=<clave> laboratorio-api python scripts/comparar_concurrencia.py [N]
Al terminar elimina las citas y franjas de prueba (use --conservar para dejarlas).
"""
import os
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta

import pyodbc

N = int(next((a for a in sys.argv[1:] if a.isdigit()), "10"))
CONSERVAR = "--conservar" in sys.argv
CADENA = (f"Driver={{ODBC Driver 18 for SQL Server}};Server=tcp:{os.environ['DB_SERVER']},1433;"
          f"Database={os.environ['DB_DATABASE']};Uid={os.environ['CONC_DB_USER']};Pwd={{{os.environ['CONC_DB_PASS']}}};"
          "Encrypt=yes;TrustServerCertificate=no;Connection Timeout=30;")
DIA = date.today() + timedelta(days=9)


def conectar():
    c = pyodbc.connect(CADENA, autocommit=True)
    c.timeout = 120
    return c


def preparar(cur):
    cur.execute("DELETE c FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id = c.franja_id "
                "WHERE f.fecha = ? AND f.hora_inicio IN ('22:00','22:30')", DIA)
    cur.execute("DELETE FROM agenda.franjas_horarias WHERE fecha = ? AND hora_inicio IN ('22:00','22:30')", DIA)
    cur.execute("INSERT INTO agenda.franjas_horarias (fecha, hora_inicio, hora_fin, capacidad) "
                "VALUES (?, '22:00', '22:30', 1), (?, '22:30', '23:00', 1)", DIA, DIA)
    cur.execute("SELECT id, hora_inicio FROM agenda.franjas_horarias WHERE fecha = ? AND hora_inicio IN ('22:00','22:30') "
                "ORDER BY hora_inicio", DIA)
    filas = cur.fetchall()
    return filas[0][0], filas[1][0]


def ronda(nombre, sql, franja):
    conexiones = [conectar() for _ in range(N)]          # conexiones abiertas antes para salir a la vez
    barrera = threading.Barrier(N)

    def intento(i):
        cur = conexiones[i].cursor()
        barrera.wait()
        t0 = time.perf_counter()
        try:
            cur.execute(sql, i + 1, franja)
            while cur.nextset():
                pass
            return "OK", (time.perf_counter() - t0) * 1000
        except pyodbc.Error as e:
            num = next((p for p in str(e).replace("(", " ").replace(")", " ").split() if p.isdigit() and len(p) == 5), "?")
            return f"ERROR {num}", (time.perf_counter() - t0) * 1000

    with ThreadPoolExecutor(max_workers=N) as ex:
        res = list(ex.map(intento, range(N)))
    for c in conexiones:
        c.close()
    return res


def estado(cur, franja):
    cur.execute("SELECT f.capacidad, f.ocupados, (SELECT COUNT(*) FROM agenda.citas c WHERE c.franja_id = f.id "
                "AND c.estado <> 'CANCELADA') FROM agenda.franjas_horarias f WHERE f.id = ?", franja)
    return cur.fetchone()


def informe(titulo, res, est):
    ok = sum(1 for r in res if r[0] == "OK")
    errores = {}
    for r in res:
        if r[0] != "OK":
            errores[r[0]] = errores.get(r[0], 0) + 1
    cap, ocup, citas = est
    consistente = citas <= cap and citas == ocup
    tiempos = sorted(r[1] for r in res)
    print(f"\n{titulo}")
    print(f"  Reservas exitosas      : {ok} de {N}")
    print(f"  Rechazos               : {errores or 'ninguno'}")
    print(f"  Capacidad / ocupados   : {cap} / {ocup}")
    print(f"  Citas realmente creadas: {citas}")
    print(f"  Tiempo (ms) min/med/max: {tiempos[0]:.0f} / {tiempos[len(tiempos)//2]:.0f} / {tiempos[-1]:.0f}")
    print(f"  Diagnóstico            : {'CONSISTENTE' if consistente else 'INCONSISTENTE (sobreventa / lost update)'}")
    return consistente


def main():
    admin = conectar()
    cur = admin.cursor()
    fa, fb = preparar(cur)
    print(f"Franjas de prueba (capacidad 1) el {DIA}: A={fa} (sin control), B={fb} (con control). {N} sesiones simultáneas.")

    ra = ronda("A", "EXEC agenda.sp_reservar_cita_sin_control @paciente_id=?, @franja_id=?, @espera='00:00:02'", fa)
    ca = informe("A) SIN control de concurrencia (sp_reservar_cita_sin_control)", ra, estado(cur, fa))

    rb = ronda("B", "EXEC agenda.sp_reservar_cita @paciente_id=?, @franja_id=?, @canal='ANGULAR', @espera_prueba='00:00:02'", fb)
    cb = informe("B) CON control de concurrencia (sp_reservar_cita: UPDLOCK/HOLDLOCK + CHECK)", rb, estado(cur, fb))

    print("\nConclusión:", "sin protección se produce sobreventa; con protección solo 1 reserva y el resto 50010."
          if (not ca and cb) else "revise los resultados.")
    if not CONSERVAR:
        # Evento de borrado en el outbox para que las réplicas (Supabase/Mongo) también eliminen las citas de prueba
        cur.execute("INSERT INTO replicacion.sync_outbox (entidad, entidad_id, operacion, payload) "
                    "SELECT 'CITA', c.id, 'D', CONCAT('{\"id_origen\":', c.id, '}') FROM agenda.citas c "
                    "JOIN agenda.franjas_horarias f ON f.id = c.franja_id "
                    "WHERE f.fecha = ? AND f.hora_inicio IN ('22:00','22:30')", DIA)
        cur.execute("DELETE c FROM agenda.citas c JOIN agenda.franjas_horarias f ON f.id = c.franja_id "
                    "WHERE f.fecha = ? AND f.hora_inicio IN ('22:00','22:30')", DIA)
        cur.execute("DELETE FROM agenda.franjas_horarias WHERE fecha = ? AND hora_inicio IN ('22:00','22:30')", DIA)
        print("Datos de prueba eliminados.")
    admin.close()


if __name__ == "__main__":
    main()
