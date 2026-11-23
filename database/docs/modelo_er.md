# Modelo Entidad-Relación – Laboratorio Clínico Distribuido

Base de datos principal: **Azure SQL Database**. Los esquemas separan los servicios lógicos de la arquitectura SOA:

| Esquema | Servicio lógico | Tablas principales |
|---|---|---|
| `seguridad` | Autenticación / autorización (JWT, roles) | roles, permisos, rol_permisos, usuarios, usuario_roles, refresh_tokens |
| `clinica` | Pacientes, personal y tratamientos | pacientes, medicos, laboratoristas, especialidades, tratamientos, tratamiento_indicaciones, seguimientos_tratamiento, observaciones_medicas |
| `agenda` | Servicio de citas | horarios_atencion, franjas_horarias, citas |
| `laboratorio` | Servicio de exámenes y resultados | info_laboratorio, categorias_examen, tipos_examen, parametros_examen, solicitudes_examen, solicitud_detalle, resultados, resultado_valores, reportes_pdf |
| `pagos` | Servicio de pagos | metodos_pago, pagos, pago_eventos |
| `notificaciones` | Servicio de notificaciones (Resend) | plantillas, notificaciones |
| `auditoria` | Registro de eventos, errores y accesos | auditoria_cambios, log_eventos, accesos, health_status |
| `replicacion` | Sincronización hacia Supabase y MongoDB | sync_outbox, sync_checkpoint, sync_ejecuciones |

## Diagrama ER (núcleo transaccional)

```mermaid
erDiagram
    ROLES ||--o{ ROL_PERMISOS : tiene
    PERMISOS ||--o{ ROL_PERMISOS : asignado
    USUARIOS ||--o{ USUARIO_ROLES : posee
    ROLES ||--o{ USUARIO_ROLES : agrupa
    USUARIOS ||--o{ REFRESH_TOKENS : emite
    USUARIOS |o--o| PACIENTES : "cuenta de"
    USUARIOS ||--o| MEDICOS : "cuenta de"
    USUARIOS ||--o| LABORATORISTAS : "cuenta de"
    ESPECIALIDADES ||--o{ MEDICOS : clasifica

    HORARIOS_ATENCION ||..o{ FRANJAS_HORARIAS : "genera (sp_generar_franjas)"
    FRANJAS_HORARIAS ||--o{ CITAS : contiene
    PACIENTES ||--o{ CITAS : reserva

    PACIENTES ||--o{ SOLICITUDES_EXAMEN : tiene
    MEDICOS |o--o{ SOLICITUDES_EXAMEN : solicita
    CITAS |o--o{ SOLICITUDES_EXAMEN : origina
    SOLICITUDES_EXAMEN ||--|{ SOLICITUD_DETALLE : incluye
    CATEGORIAS_EXAMEN ||--o{ TIPOS_EXAMEN : agrupa
    TIPOS_EXAMEN ||--o{ PARAMETROS_EXAMEN : mide
    TIPOS_EXAMEN ||--o{ SOLICITUD_DETALLE : "se solicita en"
    LABORATORISTAS |o--o{ SOLICITUD_DETALLE : "toma muestra"
    SOLICITUD_DETALLE ||--o| RESULTADOS : produce
    LABORATORISTAS ||--o{ RESULTADOS : registra
    RESULTADOS ||--|{ RESULTADO_VALORES : contiene
    PARAMETROS_EXAMEN ||--o{ RESULTADO_VALORES : valora
    RESULTADOS ||--o{ OBSERVACIONES_MEDICAS : "es observado"
    MEDICOS ||--o{ OBSERVACIONES_MEDICAS : escribe
    RESULTADOS ||--o{ REPORTES_PDF : "se exporta"
    USUARIOS ||--o{ REPORTES_PDF : genera

    PACIENTES ||--o{ TRATAMIENTOS : recibe
    MEDICOS ||--o{ TRATAMIENTOS : prescribe
    SOLICITUDES_EXAMEN |o--o{ TRATAMIENTOS : fundamenta
    TRATAMIENTOS ||--o{ TRATAMIENTO_INDICACIONES : detalla
    TRATAMIENTOS ||--o{ SEGUIMIENTOS_TRATAMIENTO : "se sigue"

    SOLICITUDES_EXAMEN ||--o{ PAGOS : "se paga con"
    PACIENTES ||--o{ PAGOS : realiza
    METODOS_PAGO ||--o{ PAGOS : usa
    PAGOS ||--|{ PAGO_EVENTOS : historial

    PLANTILLAS ||--o{ NOTIFICACIONES : formatea
    USUARIOS |o--o{ NOTIFICACIONES : recibe

    PACIENTES {
        int id PK
        int usuario_id FK "UNIQUE filtrado, NULL = ventanilla"
        varchar cedula UK
        nvarchar nombres
        nvarchar apellidos
        date fecha_nacimiento
        char sexo "M/F/O"
        varchar tipo_sangre
        rowversion row_ver
    }
    FRANJAS_HORARIAS {
        int id PK
        date fecha "UK(fecha,hora_inicio)"
        time hora_inicio
        time hora_fin
        smallint capacidad
        smallint ocupados "CHECK 0<=ocupados<=capacidad"
        varchar estado "DISPONIBLE/LLENA/BLOQUEADA"
        rowversion row_ver
    }
    CITAS {
        int id PK
        varchar codigo UK
        int paciente_id FK
        int franja_id FK
        varchar estado
        varchar canal
        rowversion row_ver
    }
    SOLICITUDES_EXAMEN {
        int id PK
        varchar codigo UK
        int paciente_id FK
        int medico_solicitante_id FK
        int cita_id FK
        varchar estado
        decimal total "= subtotal - descuento"
    }
    SOLICITUD_DETALLE {
        int id PK
        int solicitud_id FK
        int tipo_examen_id FK "UK(solicitud,tipo)"
        decimal precio_unitario "precio congelado"
        varchar estado
        varchar codigo_muestra UK
    }
    RESULTADOS {
        int id PK
        int detalle_id FK, UK
        int laboratorista_id FK
        varchar estado "BORRADOR/VALIDADO/PUBLICADO/CORREGIDO"
        int version
        rowversion row_ver
    }
    RESULTADO_VALORES {
        int id PK
        int resultado_id FK
        int parametro_id FK
        decimal valor_numerico
        nvarchar valor_texto
        bit fuera_rango
    }
    PAGOS {
        int id PK
        varchar codigo UK
        int solicitud_id FK
        int metodo_id FK
        decimal monto
        varchar estado
        varchar idempotency_key UK
        varchar referencia_externa UK
        rowversion row_ver
    }
    TRATAMIENTOS {
        int id PK
        int paciente_id FK
        int medico_id FK
        int solicitud_id FK
        nvarchar diagnostico
        varchar cie10
        varchar estado
    }
```

## Componentes transversales (sin FK hacia el núcleo, por diseño)

```mermaid
erDiagram
    SYNC_OUTBOX {
        bigint id PK "orden incremental de eventos"
        varchar entidad
        int entidad_id
        char operacion
        nvarchar payload "JSON listo para destino"
        bigint version_origen "ROWVERSION"
        varchar estado_supabase
        varchar estado_mongo
    }
    SYNC_CHECKPOINT {
        varchar destino PK
        bigint ultimo_id "marca de agua"
    }
    SYNC_EJECUCIONES {
        bigint id PK
        varchar destino
        int leidos
        int exitosos
        int fallidos
    }
    AUDITORIA_CAMBIOS {
        bigint id PK
        varchar tabla
        int registro_id
        char accion
        nvarchar valores_antes "JSON"
        nvarchar valores_despues "JSON"
    }
    SYNC_CHECKPOINT ||..o{ SYNC_OUTBOX : "avanza sobre"
    SYNC_EJECUCIONES ||..o{ SYNC_OUTBOX : "procesa lote"
```

`auditoria_cambios`, `log_eventos` y `sync_outbox` no tienen claves foráneas hacia las tablas de negocio: guardan copias (JSON) y deben conservarse aunque el registro de origen cambie o se elimine. Esto también evita que la auditoría bloquee operaciones del núcleo.

## Normalización

**1FN.** Todos los atributos son atómicos. Los conjuntos repetitivos se separaron en tablas propias:
los exámenes de una solicitud (`solicitud_detalle`), los valores de un resultado (`resultado_valores`), las
indicaciones de un tratamiento (`tratamiento_indicaciones`) y los roles de un usuario (`usuario_roles`).

**2FN.** Las tablas con clave compuesta (`rol_permisos`, `usuario_roles`) solo contienen atributos que dependen
de la clave completa. En las demás tablas la clave primaria es simple (`id` IDENTITY) y las claves naturales
(`cedula`, `codigo`, `email`, `jti`, `idempotency_key`) se protegen con restricciones `UNIQUE`.

**3FN.** No hay dependencias transitivas: la especialidad del médico, la categoría del examen, el método de pago
y la plantilla de correo están en catálogos referenciados por FK. Los datos personales del paciente no se repiten
en citas, pagos ni resultados; se obtienen por join (vistas `vw_*`).

**Desnormalizaciones justificadas:**

| Atributo | Motivo |
|---|---|
| `franjas_horarias.ocupados` | Contador para control de concurrencia: se actualiza en la misma transacción que la cita bajo `UPDLOCK`; un `CHECK` impide sobreventa. Se verifica con la consulta 22-a de `07_consultas_evidencia.sql`. |
| `solicitud_detalle.precio_unitario` | Congela el precio vigente al momento de la solicitud (histórico), aunque cambie el catálogo. |
| `solicitudes_examen.subtotal/total` | Total auditable de la orden; `CHECK (total = subtotal - descuento)`. |
| `pagos.paciente_id` | Permite filtrar pagos por paciente sin join y validar pertenencia en la API. |
| `sync_outbox.payload` | Documento JSON listo para destinos con modelos distintos (PostgreSQL desnormalizado y MongoDB documental). |

## Restricciones de integridad relevantes

- **Concurrencia de reservas:** `ck_fra_ocupados` (0 ≤ ocupados ≤ capacidad) + índice único filtrado
  `ux_citas_paciente_franja_activa` + `sp_reservar_cita` con `UPDLOCK, HOLDLOCK`.
- **Pagos:** `ux_pagos_solicitud_aprobado` (un único pago aprobado por solicitud), `uq_pagos_idempotency`,
  `ux_pago_eventos_externo` (webhook procesado una sola vez), máquina de estados validada en `sp_confirmar_pago`.
- **Resultados:** un resultado por examen (`uq_resultados_detalle`), parámetros que deben pertenecer al tipo de examen,
  validación obligatoria antes de publicar (`ck_res_validacion`), control optimista con `row_ver`.
- **Dominio:** `CHECK` de estados, cédula numérica de 10–13 dígitos, correo con formato, fechas coherentes, montos ≥ 0,
  JSON válido (`ISJSON`).

## Flujo de replicación

```mermaid
flowchart LR
    API[APIs Flask x4] -->|EXEC sp_*| SQL[(Azure SQL)]
    SQL -->|triggers, misma transacción| OUT[replicacion.sync_outbox]
    W[Worker de sincronización<br/>contenedor Docker] -->|sp_obtener_pendientes<br/>READPAST + lease| OUT
    W -->|fn_aplicar_evento<br/>upsert por versión| SB[(Supabase<br/>contingencia)]
    W -->|insert idempotente<br/>por outbox_id| MG[(MongoDB Atlas)]
    W -->|sp_marcar_sincronizado / sp_marcar_error<br/>sp_registrar_ejecucion| SQL
    API -. Azure SQL caído .->|solo lectura| SB
```
