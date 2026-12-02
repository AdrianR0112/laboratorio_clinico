# Base de datos – Plataforma distribuida de Laboratorio Clínico

Scripts de la **Fase II** (base principal en Azure SQL) y de soporte para la **Fase III**
(replicación hacia Supabase y MongoDB Atlas) y la **Fase VI** (control de concurrencia).

```
database/
├── azure-sql/                     Base principal (T-SQL, Azure SQL Database)
│   ├── 00_drop_all.sql            Limpieza total (permite re-ejecutar todo)
│   ├── 01_schemas_tables.sql      8 esquemas, 4 secuencias, 38 tablas, PK/FK/UNIQUE/CHECK/DEFAULT
│   ├── 02_indexes.sql             Índices de rendimiento + 7 índices únicos filtrados (reglas de negocio)
│   ├── 03_views_functions.sql     Funciones de serialización JSON (payload de replicación) y vistas
│   ├── 04_triggers.sql            Auditoría (antes/después en JSON) + outbox transaccional
│   ├── 05_stored_procedures.sql   Operaciones críticas transaccionales (citas, pagos, resultados, ...)
│   ├── 06_seed_data.sql           Datos sintéticos generados a través de los procedimientos
│   ├── 07_consultas_evidencia.sql Consultas de funcionamiento + verificaciones de integridad
│   ├── 08_pruebas_concurrencia.sql Reserva simultánea: sin control vs. con control
│   └── 09_usuarios_permisos_db.sql Usuarios contenidos de mínimo privilegio
├── supabase/                      Base de contingencia (PostgreSQL, solo lectura para las APIs)
│   ├── 01_schema_contingencia.sql Tablas réplica + fn_aplicar_evento (upsert idempotente por versión)
│   ├── 02_rls_solo_lectura.sql    Roles sync_writer / api_contingencia, RLS
│   └── 03_consultas_contingencia.sql Consultas permitidas y evidencias de consistencia
├── mongodb/colecciones.js         Colecciones, validadores $jsonSchema e índices (mongosh)
└── docs/
    ├── modelo_er.md               Diagrama ER (Mermaid), normalización y restricciones
    └── diccionario_datos.md       Diccionario de datos
```

## Orden de ejecución

Las citas actuales son **consultas médicas gratuitas**. Ejecutar las migraciones Azure en orden hasta
`15_consultas_medicas.sql`; esta última reemplaza el flujo de recepción de los scripts 13/14 y elimina
el trigger que atendía citas al tomar muestras. Cada reserva nueva exige un médico y evita solapamientos.
Los pagos y las solicitudes permanecen independientes. Las citas antiguas conservan su historial;
administración asigna explícitamente las pendientes desde Agenda médica.

En instalaciones existentes, aplicar **antes** `supabase/04_citas_medicas.sql` para recibir el médico
en la réplica de contingencia. Reiniciar API/worker y actualizar ambos clientes después de las migraciones.
No reejecutar migraciones anteriores por separado después del 15. `desplegar_azure.sh` incluye el 15.
Pruebas actuales: `tests/probar_consultas.ps1` (base SQL Server local aislada, datos ficticios).
Incluyen dos conexiones que reservan simultáneamente horarios solapados del mismo médico:
una reserva se acepta y la otra se rechaza, sin consumir un segundo cupo.
`tests/probar_recepcion.ps1` conserva la regresión del antiguo flujo 14, no valida el modelo actual.

### Azure SQL
Conectarse a la base del proyecto (Azure Data Studio, SSMS o `sqlcmd`) y ejecutar en orden `00` → `07`, luego `09`.
El `08` se ejecuta en **dos sesiones** siguiendo las instrucciones del propio script.

```bash
for f in 00 01 02 03 04 05 06 07; do sqlcmd -S <servidor>.database.windows.net -d <base> -U <usuario> -P '<clave>' -I -b -i azure-sql/${f}_*.sql; done
```

> `-I` activa `QUOTED_IDENTIFIER` (requerido por los índices filtrados). Los scripts también lo fijan al inicio.

### Supabase
SQL Editor → ejecutar `01`, `02` (reemplazando las contraseñas `<<...>>`) y usar `03` para consultas.

### MongoDB Atlas
```bash
mongosh "mongodb+srv://<cluster>.mongodb.net/" --username <usuario> --file mongodb/colecciones.js
```

## Usuarios de prueba (datos sintéticos)

Contraseña de todos: `Lab2026*` (hash `pbkdf2:sha256` de werkzeug ya cargado en `06_seed_data.sql`).

| Rol | Correo |
|---|---|
| Administrador | `admin@bioandes.test` |
| Médicos | `medico1@bioandes.test` … `medico5@bioandes.test` |
| Laboratoristas | `laboratorista1@bioandes.test` … `laboratorista4@bioandes.test` |
| Pacientes | `paciente01@correo.test` … `paciente25@correo.test` |

## Contrato con las APIs Flask

Al abrir cada conexión la API fija el contexto (queda registrado en la auditoría):

```sql
EXEC sp_set_session_context @key = N'usuario_id', @value = N'<id del JWT>';
EXEC sp_set_session_context @key = N'instancia',  @value = N'api1';
```

| Servicio lógico | Procedimientos |
|---|---|
| Seguridad | `seguridad.sp_registrar_paciente`, `sp_crear_personal`, `sp_obtener_usuario_login`, `sp_registrar_acceso`, `sp_guardar/validar/revocar_refresh_token`, `sp_cambiar_password`, `sp_asignar_rol` |
| Citas médicas | `agenda.sp_generar_franjas`, `sp_reservar_cita`, `sp_cancelar_cita`, `sp_actualizar_estado_cita`, `sp_asignar_medico_cita`; vista `vw_franjas_disponibles` |
| Exámenes y resultados | `laboratorio.sp_crear_solicitud`, `sp_anular_solicitud`, `sp_registrar_muestra`, `sp_registrar_resultado`, `sp_validar_publicar_resultado`, `sp_registrar_reporte_pdf` |
| Pagos | `pagos.sp_iniciar_pago`, `sp_asignar_referencia_pago`, `sp_confirmar_pago` (webhook), `sp_expirar_pagos_pendientes` (job) |
| Tratamientos | `clinica.sp_registrar_observacion`, `sp_registrar_tratamiento`, `sp_registrar_seguimiento` |
| Notificaciones | `notificaciones.sp_obtener_pendientes`, `sp_marcar_enviada`, `sp_marcar_fallida` |
| Replicación | `replicacion.sp_obtener_pendientes`, `sp_marcar_sincronizado`, `sp_marcar_error`, `sp_registrar_ejecucion`, `sp_reencolar_todo`, `sp_reintentar_fallidos`, `sp_obtener_auditoria_pendiente`, `sp_confirmar_auditoria` |
| Operación | `dbo.sp_health_check` (decide Azure SQL vs. Supabase), `auditoria.sp_registrar_log`, `auditoria.sp_registrar_health` |

Los errores de negocio usan `THROW 50xxx` (lista en la cabecera de `05_stored_procedures.sql`) para mapearlos a HTTP 4xx;
`50020` indica conflicto de concurrencia (HTTP 409).

## Ciclo del worker de replicación

```
loop cada N segundos:
  filas = EXEC replicacion.sp_obtener_pendientes 'SUPABASE', 100
  por cada fila: SELECT contingencia.fn_aplicar_evento(outbox_id, entidad, operacion, payload::jsonb, created_at)   -- Supabase
  EXEC replicacion.sp_marcar_sincronizado 'SUPABASE', '[ids ok]'  /  sp_marcar_error por cada fallo
  (igual para 'MONGO': insert en eventos_replicados con outbox_id único + upsert del documento vigente)
  EXEC replicacion.sp_registrar_ejecucion ...   -- evidencia real de cada ciclo
```

Los datos semilla ya generaron sus eventos en el outbox, así que la primera ejecución del worker llena Supabase y MongoDB.
`EXEC replicacion.sp_reencolar_todo;` solo hace falta para reconstruir una base de contingencia nueva o vacía.

Los datos semilla dejan las notificaciones (correos `.test`) como `FALLIDA` para no enviarlas; registre un paciente con un
correo real desde el portal para la demostración con Resend.
