"""Cliente SOAP independiente (zeep) que consume el servicio a partir de su WSDL.

Uso: python scripts/cliente_soap.py [URL_BASE] [CEDULA]
Requiere la variable de entorno SOAP_API_KEY.
"""
import os
import sys
from datetime import date, timedelta

import requests
from zeep import Client, Settings
from zeep.transports import Transport

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000").rstrip("/")
CEDULA = sys.argv[2] if len(sys.argv) > 2 else "1850000001"

sesion = requests.Session()
sesion.headers["X-API-Key"] = os.environ["SOAP_API_KEY"]
cliente = Client(f"{BASE}/soap/laboratorio?wsdl", transport=Transport(session=sesion, timeout=30),
                 settings=Settings(strict=True))
servicio = cliente.create_service("{http://laboratorio.clinico/soap}LaboratorioBinding", f"{BASE}/soap/laboratorio")

print("Operaciones del WSDL:", [op for op in cliente.service._binding._operations])

r = servicio.ConsultarResultados(cedula=CEDULA)
print(f"\nConsultarResultados({CEDULA}) -> origen {r.origenDatos}, {len(r.resultado)} resultado(s)")
for res in r.resultado:
    print(f"  {res.solicitud} | {res.examen} | {res.estado}")
    for v in res.valores.valor:
        print(f"      {v.parametro}: {v.valor} {v.unidad or ''} [{v.referencia or ''}]{'  <-- FUERA DE RANGO' if v.fueraRango else ''}")

e = servicio.ConsultarEstadoSolicitud(codigo="SOL-000001")
print(f"\nConsultarEstadoSolicitud(SOL-000001) -> {e.estado}, pago {e.estadoPago}, "
      f"{e.examenesCompletados}/{e.totalExamenes} exámenes, total ${e.total}")

manana = date.today() + timedelta(days=1)
d = servicio.ConsultarDisponibilidad(fecha=manana)
print(f"\nConsultarDisponibilidad({manana}) -> {len(d.franja)} franjas con cupo")
for f in d.franja[:5]:
    print(f"  {f.horaInicio}-{f.horaFin}  cupos {f.cuposLibres}")
