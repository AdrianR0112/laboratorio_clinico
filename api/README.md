# API Flask – Laboratorio Clínico Distribuido

API REST + SOAP para el Proyecto Final Integrador. Se conecta a **Azure SQL** con el usuario de mínimo
privilegio `app_api` y usa **Supabase** como contingencia de solo lectura cuando Azure no responde.

## Levantar

```bash
cp .env.example .env      # completar valores (el .env real no se versiona)
docker compose up -d --build
```

- API: http://localhost:8000 · Swagger/OpenAPI: http://localhost:8000/docs · `GET /openapi.json`
- SOAP: http://localhost:8000/soap/laboratorio?wsdl (cabecera `X-API-Key`)
- Contenedores: `laboratorio-api` (gunicorn, 2 workers × 8 hilos) y `laboratorio-worker`
  (replicación Supabase/Mongo, correos con Resend, expiración de pagos).
- `INSTANCE_NAME` identifica la instancia (cabecera `X-Instance`); en las VMs se levantan api1…api4 con la misma imagen.

## Pruebas incluidas

Consultas médicas y permisos (sin conexiones externas): `python -m unittest discover -s tests -v`.
Las pruebas SQL están en `database/tests/probar_consultas.ps1`; crean una base local aislada con datos ficticios.

### Consultas médicas gratuitas

Las citas son consultas con un médico tratante. El paciente elige médico y horario en Flutter.
Angular muestra **Agenda médica** al médico (solo sus citas) y al administrador (todas, para asignación).
El laboratorista no tiene permisos sobre citas; sigue trabajando con solicitudes, muestras y resultados.

El médico inicia la consulta (`CONFIRMADA`, presentada como **En consulta**) y la finaliza (`ATENDIDA`)
el día programado, sin exigir solicitud, muestra ni pago. Solo una reserva sin iniciar puede pasar a
`NO_ASISTIO` después de la hora. Los exámenes se solicitan y pagan independientemente; registrar muestras
o aprobar pagos nunca atiende una consulta. Los vínculos anteriores se conservan solo como historial.

- `GET /api/citas/medicos`: nombres y especialidades de médicos activos.
- `GET /api/citas/franjas?medico_id=…`: disponibilidad del médico elegido.
- `POST /api/citas`: `franja_id` y `medico_id` obligatorios; sin precio ni pago.
- `GET /api/citas`: paciente ve las suyas, médico solo las que tiene asignadas, administrador ve todas.
- `PATCH /api/citas/{id}/estado`: médico asignado, con `If-Match`; `CONFIRMADA`, `ATENDIDA` o `NO_ASISTIO`.
- `PUT /api/citas/{id}/medico`: administrador, con `If-Match` y `{ "medico_id": 123 }`.
- Se retiraron `/api/citas/vinculables` y `/api/solicitudes/{id}/cita`; crear solicitudes ya no acepta `cita_id`.

Se usan los horarios generales configurados del centro para los médicos activos. Se permite una consulta
simultánea por médico, se respeta el cupo total del centro y se mantiene una cita activa por paciente/día.
La reserva y la reasignación se serializan por fecha y comprueban también franjas parcialmente superpuestas.
Todavía no se modelan turnos ni vacaciones individuales de los médicos.

**Actualizar una instalación existente:** aplicar primero `database/supabase/04_citas_medicas.sql`, después
`database/azure-sql/15_consultas_medicas.sql` (requiere el 14), y reconstruir/reiniciar API y worker junto con
los clientes Angular/Flutter. No volver a ejecutar 13 o 14 después del 15, porque reinstalarían el flujo anterior.
Las citas anteriores permanecen sin médico hasta que el administrador asigne explícitamente las pendientes
desde Agenda médica. Las históricas no se reasignan ni cambian de estado automáticamente.

```bash
docker exec laboratorio-api python scripts/smoke_test.py            # flujo completo (34 verificaciones)
docker exec laboratorio-api python scripts/prueba_concurrencia.py http://127.0.0.1:8000 20
docker exec laboratorio-api python scripts/cliente_soap.py           # cliente SOAP independiente (zeep)
```

## Servicios (SOA)

| Servicio | Prefijo | Notas |
|---|---|---|
| Salud | `/health`, `/health/ready` | Liveness para el balanceador; readiness con estado Azure/Supabase y modo |
| Autenticación | `/api/auth` | registro, login, refresh (rotación), logout, me, password |
| Usuarios | `/api/usuarios` | ADMIN: personal, roles, activar/desactivar, catálogos |
| Público | `/api/publico` | laboratorio, exámenes, categorías (sin login, con contingencia) |
| Citas | `/api/citas` | franjas, reserva, listado, detalle (ETag), cancelar (If-Match), estado (If-Match obligatorio) |
| Exámenes | `/api/solicitudes` | solicitudes, anulación, toma de muestra, lista de trabajo |
| Resultados | `/api/resultados` | registro/corrección, validación (If-Match), consulta, PDF, observaciones médicas |
| Pagos | `/api/pagos` | inicio idempotente (`Idempotency-Key`), PayPal Sandbox (orden, retorno con captura, polling, webhook), transferencia/QR con comprobante, confirmación manual, expiración |
| Tratamientos | `/api/tratamientos` | prescripción con indicaciones, seguimiento (ALTA finaliza) |
| Notificaciones | `/api/notificaciones` | cola de correos (Resend) |
| Catálogo | `/api/catalogo` | ADMIN (`examenes:catalogo`): categorías, tipos de examen (PUT con If-Match obligatorio), parámetros y rangos |
| Reportes | `/api/reportes` | ingresos, producción del laboratorio, exámenes más solicitados, resultados fuera de rango, citas — JSON/CSV/PDF según rol |
| Admin | `/api/admin` | dashboard, replicación, auditoría, logs, accesos |

## Concurrencia y consistencia

- **Reserva del mismo horario:** `agenda.sp_reservar_cita` bloquea la franja (`UPDLOCK, HOLDLOCK`) y la BD tiene
  `CHECK (ocupados <= capacidad)`; la API responde **409** a quien llega tarde. Probado con 20 peticiones simultáneas:
  2 reservas para 2 cupos, 18 × 409, sin sobreventa.
- **Control optimista:** los GET de citas y resultados devuelven `ETag` (ROWVERSION). Las modificaciones con `If-Match`
  desactualizado reciben **409**; validar resultados y cambiar estado de cita exigen `If-Match` (**428** si falta).
- **Pagos idempotentes:** `Idempotency-Key` por usuario; repetir la petición devuelve el mismo pago
  (`Idempotent-Replayed: true`). Webhooks deduplicados por id de evento; un solo pago aprobado por solicitud.
- **Reintentos:** pausa de Azure SQL serverless (40613), throttling y deadlocks (1205) se reintentan con backoff.
  Una escritura interrumpida a mitad no se reintenta (no se sabe si se aplicó).
- **Contingencia:** tras fallar Azure, la instancia abre el circuito 30 s: las lecturas permitidas (catálogo, resultados,
  citas y tratamientos del paciente, SOAP ConsultarResultados) salen de Supabase con `X-Data-Source: supabase`;
  las escrituras responden **503 MODO_CONTINGENCIA**.

## Errores

Formato único: `{"error": true, "status", "mensaje", "codigo", "request_id", "detalle"?}`.
Los `THROW 50xxx` de los procedimientos se traducen a HTTP (ver `app/errors.py`). Los errores 5xx se registran en
`auditoria.log_eventos`; todos los accesos se escriben como logs JSON en stdout.

## Pagos de prueba

Sin dinero real. Métodos: `PAYPAL_SANDBOX`, `TRANSFERENCIA`, `QR` (paciente) y `EFECTIVO` (solo ventanilla).

`GET /api/pagos/metodos` devuelve los medios activos para el usuario autenticado; el efectivo no se ofrece al
paciente. El portal usa esta lista para evitar opciones deshabilitadas en la base de datos.

| Método | Flujo |
|---|---|
| `PAYPAL_SANDBOX` | `POST /api/pagos` crea la orden en PayPal (Orders API v2, `PayPal-Request-Id` idempotente) y devuelve `checkout.url`. El paciente aprueba en sandbox.paypal.com; PayPal redirige a `GET /api/pagos/paypal/retorno`, donde **la API captura la orden**, valida monto y moneda, registra el pago (`evento_externo_id` = id de captura) y redirige al portal (`PORTAL_PACIENTE_URL/#/paciente/solicitudes/{id}?pago=aprobado`). Cancelar → `GET /api/pagos/paypal/cancelado` → RECHAZADO. Respaldo: `GET /api/pagos/{id}/estado` (captura si quedó aprobada) y `POST /api/pagos/webhook/paypal` (firma verificada; requiere dominio público y `PAYPAL_WEBHOOK_ID`) |
| `TRANSFERENCIA`, `QR` | Instrucciones con los datos bancarios de `BANCO_*` (QR en PNG: `GET /api/pagos/{id}/qr`). El paciente reporta su comprobante (`POST /api/pagos/{id}/comprobante` → PROCESANDO) y el laboratorista confirma o rechaza (`confirmar-manual`) |
| `EFECTIVO` | Solo personal en ventanilla: registra y confirma con el número de recibo |

Configurar PayPal Sandbox: en https://developer.paypal.com → Apps & Credentials (modo **Sandbox**) crear una app REST y
copiar Client ID y Secret a `PAYPAL_CLIENT_ID` / `PAYPAL_CLIENT_SECRET`; en *Sandbox accounts* usar la cuenta
**Personal** (comprador) para aprobar los pagos de prueba.

PayPal expira a los `PAGO_MINUTOS_EXPIRACION` minutos y transferencia/QR a las `PAGO_HORAS_EXPIRACION_MANUAL` horas
(job del worker cada 60 s).

## Correo

El worker envía la cola con Resend. Las direcciones de dominios reservados (`.test`, `.example`, …) de los datos
sintéticos se marcan como FALLIDA sin enviarse. Para probar un envío real registre un paciente con un correo real.

Interfaces consumidas por cada cliente (Flutter pacientes / Angular personal): [docs/interfaces_clientes.md](../docs/interfaces_clientes.md).
