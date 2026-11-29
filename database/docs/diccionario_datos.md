# Diccionario de datos – Azure SQL Database

Convenciones: **PK** clave primaria · **FK** clave foránea · **UQ** único · **UQf** único filtrado (índice) · **CK** check · **DF** valor por defecto.
Todas las fechas `DATETIME2` se almacenan en **UTC** (`SYSUTCDATETIME()`); `dbo.fn_ahora_local()` da la hora de Ecuador.
`row_ver ROWVERSION` = versión de fila para control optimista y orden de replicación.

---

## Esquema `seguridad`

### seguridad.roles — Roles del sistema
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(30) | No | UQ | CK: PACIENTE, LABORATORISTA, MEDICO, ADMIN |
| nombre | NVARCHAR(80) | No | | Nombre visible |
| descripcion | NVARCHAR(250) | Sí | | |
| activo | BIT | No | | DF 1 |
| created_at | DATETIME2(0) | No | | DF SYSUTCDATETIME() |

### seguridad.permisos — Permisos granulares (`modulo:accion`)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(60) | No | UQ | p. ej. `resultados:validar` |
| modulo | VARCHAR(40) | No | | Agrupa permisos |
| descripcion | NVARCHAR(250) | Sí | | |

### seguridad.rol_permisos — Matriz rol-permiso (N:M)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| rol_id | INT | No | PK, FK→roles | |
| permiso_id | INT | No | PK, FK→permisos | |

### seguridad.usuarios — Cuentas de acceso
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| email | NVARCHAR(150) | No | UQ | CK formato correo |
| password_hash | NVARCHAR(255) | No | | Hash werkzeug/bcrypt; CK longitud ≥ 20. No se audita ni es legible por `app_api` |
| activo | BIT | No | | DF 1 |
| email_verificado | BIT | No | | DF 0 |
| intentos_fallidos | TINYINT | No | | DF 0; se reinicia al ingresar |
| bloqueado_hasta | DATETIME2(0) | Sí | | Bloqueo tras 5 fallos (15 min) |
| ultimo_acceso | DATETIME2(0) | Sí | | |
| created_at / updated_at | DATETIME2(0) | No | | DF SYSUTCDATETIME() |
| row_ver | ROWVERSION | No | | |

### seguridad.usuario_roles — Roles de cada usuario (N:M)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| usuario_id | INT | No | PK, FK→usuarios | |
| rol_id | INT | No | PK, FK→roles | |
| asignado_en | DATETIME2(0) | No | | DF SYSUTCDATETIME() |

### seguridad.refresh_tokens — Tokens de refresco JWT (revocación)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| usuario_id | INT | No | FK→usuarios | |
| jti | VARCHAR(64) | No | UQ | Identificador único del token |
| expira_en | DATETIME2(0) | No | | CK expira_en > created_at |
| revocado | BIT | No | | DF 0 |
| revocado_en | DATETIME2(0) | Sí | | |
| ip | VARCHAR(45) | Sí | | IPv4/IPv6 |
| user_agent | NVARCHAR(300) | Sí | | |
| created_at | DATETIME2(0) | No | | DF |

---

## Esquema `clinica`

### clinica.especialidades
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| nombre | NVARCHAR(100) | No | UQ | |
| descripcion | NVARCHAR(250) | Sí | | |

### clinica.pacientes
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| usuario_id | INT | Sí | FK→usuarios, UQf | NULL = registrado en ventanilla sin cuenta |
| cedula | VARCHAR(13) | No | UQ | CK 10–13 dígitos numéricos |
| nombres / apellidos | NVARCHAR(100) | No | | |
| fecha_nacimiento | DATE | No | | CK > 1900-01-01 y ≤ hoy |
| sexo | CHAR(1) | No | | CK M, F, O |
| telefono | VARCHAR(15) | Sí | | |
| email | NVARCHAR(150) | Sí | | CK formato correo |
| direccion | NVARCHAR(250) | Sí | | |
| tipo_sangre | VARCHAR(3) | Sí | | CK A±, B±, AB±, O± |
| alergias | NVARCHAR(500) | Sí | | |
| contacto_emergencia | NVARCHAR(150) | Sí | | |
| activo | BIT | No | | DF 1 (borrado lógico) |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### clinica.medicos — Médicos tratantes
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| usuario_id | INT | No | FK→usuarios, UQ | |
| cedula | VARCHAR(13) | No | UQ | CK numérica |
| nombres / apellidos | NVARCHAR(100) | No | | |
| especialidad_id | INT | No | FK→especialidades | |
| registro_profesional | VARCHAR(30) | No | UQ | Registro MSP/SENESCYT |
| telefono | VARCHAR(15) | Sí | | |
| activo | BIT | No | | DF 1 |
| created_at | DATETIME2(0) | No | | DF |

### clinica.laboratoristas
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| usuario_id | INT | No | FK→usuarios, UQ | |
| cedula | VARCHAR(13) | No | UQ | CK numérica |
| nombres / apellidos | NVARCHAR(100) | No | | |
| registro_profesional | VARCHAR(30) | No | UQ | |
| area | NVARCHAR(80) | Sí | | Hematología, Bioquímica, ... |
| telefono | VARCHAR(15) | Sí | | |
| activo | BIT | No | | DF 1 |
| created_at | DATETIME2(0) | No | | DF |

### clinica.observaciones_medicas — Revisión de resultados por el médico
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| resultado_id | INT | No | FK→laboratorio.resultados | Solo resultados publicados (validado en SP) |
| medico_id | INT | No | FK→medicos | |
| observacion | NVARCHAR(2000) | No | | CK longitud ≥ 3 |
| created_at | DATETIME2(0) | No | | DF |

### clinica.tratamientos
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| paciente_id | INT | No | FK→pacientes | |
| medico_id | INT | No | FK→medicos | |
| solicitud_id | INT | Sí | FK→laboratorio.solicitudes_examen | Exámenes que fundamentan el tratamiento |
| diagnostico | NVARCHAR(300) | No | | |
| cie10 | VARCHAR(10) | Sí | | Código CIE-10 |
| descripcion | NVARCHAR(2000) | Sí | | |
| fecha_inicio | DATE | No | | |
| fecha_fin | DATE | Sí | | CK ≥ fecha_inicio |
| estado | VARCHAR(12) | No | | DF ACTIVO; CK ACTIVO, FINALIZADO, SUSPENDIDO |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### clinica.tratamiento_indicaciones — Medicación / indicaciones
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| tratamiento_id | INT | No | FK→tratamientos (ON DELETE CASCADE) | |
| medicamento | NVARCHAR(150) | No | | |
| dosis / frecuencia | NVARCHAR(60) | No | | |
| duracion_dias | SMALLINT | Sí | | CK 1–365 |
| via | VARCHAR(20) | No | | DF ORAL; CK ORAL, INTRAVENOSA, INTRAMUSCULAR, SUBCUTANEA, TOPICA, INHALATORIA, OTRA |
| indicaciones | NVARCHAR(500) | Sí | | |

### clinica.seguimientos_tratamiento
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| tratamiento_id | INT | No | FK→tratamientos | |
| medico_id | INT | No | FK→medicos | |
| fecha | DATETIME2(0) | No | | DF |
| nota | NVARCHAR(2000) | No | | |
| evolucion | VARCHAR(12) | No | | CK MEJORA, ESTABLE, EMPEORA, ALTA (ALTA finaliza el tratamiento) |

---

## Esquema `agenda`

### agenda.horarios_atencion — Plantilla semanal
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| dia_semana | TINYINT | No | UQ(dia, hora_inicio) | CK 1 (lunes) – 7 (domingo) |
| hora_inicio / hora_fin | TIME(0) | No | | CK fin > inicio |
| duracion_slot_min | SMALLINT | No | | DF 30; CK 5–240 |
| capacidad_por_slot | SMALLINT | No | | DF 3; CK 1–50 |
| activo | BIT | No | | DF 1 |

### agenda.franjas_horarias — Cupos reservables
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| fecha | DATE | No | UQ(fecha, hora_inicio) | |
| hora_inicio / hora_fin | TIME(0) | No | | CK fin > inicio |
| capacidad | SMALLINT | No | | CK > 0 |
| ocupados | SMALLINT | No | | DF 0; **CK 0 ≤ ocupados ≤ capacidad** (barrera contra sobreventa) |
| estado | VARCHAR(12) | No | | DF DISPONIBLE; CK DISPONIBLE, LLENA, BLOQUEADA |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### agenda.citas
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(20) | No | UQ | `CIT-000001` (secuencia `agenda.seq_cita`) |
| paciente_id | INT | No | FK→clinica.pacientes; UQf(paciente, franja) si estado ≠ CANCELADA | |
| franja_id | INT | No | FK→franjas_horarias | |
| estado | VARCHAR(12) | No | | DF RESERVADA; CK RESERVADA, CONFIRMADA, ATENDIDA, CANCELADA, NO_ASISTIO |
| motivo | NVARCHAR(300) | Sí | | |
| canal | VARCHAR(15) | No | | DF WEB_FLUTTER; CK WEB_FLUTTER, ANGULAR, VENTANILLA, SOAP |
| cancelada_en | DATETIME2(0) | Sí | | CK obligatorio solo si estado = CANCELADA |
| motivo_cancelacion | NVARCHAR(300) | Sí | | |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | Control optimista en cancelación/cambio de estado |

---

## Esquema `laboratorio`

### laboratorio.info_laboratorio — Información pública (portal)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| nombre | NVARCHAR(150) | No | | |
| ruc | VARCHAR(13) | No | UQ | |
| direccion | NVARCHAR(250) | No | | |
| telefono | VARCHAR(30) | Sí | | |
| email | NVARCHAR(150) | Sí | | |
| horario_texto | NVARCHAR(250) | Sí | | |
| descripcion | NVARCHAR(1000) | Sí | | |
| sitio_web | NVARCHAR(200) | Sí | | Dominio DuckDNS |
| updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### laboratorio.categorias_examen
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| nombre | NVARCHAR(100) | No | UQ | |
| descripcion | NVARCHAR(250) | Sí | | |

### laboratorio.tipos_examen — Catálogo
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(20) | No | UQ | p. ej. HEM-001 |
| nombre | NVARCHAR(150) | No | | |
| categoria_id | INT | No | FK→categorias_examen | |
| descripcion | NVARCHAR(500) | Sí | | |
| precio | DECIMAL(10,2) | No | | CK ≥ 0 |
| tipo_muestra | NVARCHAR(50) | No | | Sangre, Orina, Heces, Hisopado |
| requiere_ayuno | BIT | No | | DF 0 |
| preparacion | NVARCHAR(500) | Sí | | Indicaciones al paciente |
| tiempo_entrega_horas | INT | No | | DF 24; CK 1–720 |
| activo | BIT | No | | DF 1 |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### laboratorio.parametros_examen — Analitos y rangos de referencia
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| tipo_examen_id | INT | No | FK→tipos_examen; UQ(tipo, nombre) | |
| nombre | NVARCHAR(100) | No | | |
| unidad | NVARCHAR(30) | Sí | | |
| valor_min / valor_max | DECIMAL(12,4) | Sí | | CK min ≤ max |
| referencia_texto | NVARCHAR(150) | Sí | | Cualitativos (Negativo, No reactivo); `Informativo` = no se marca fuera de rango. CK al menos un rango o referencia |
| orden | SMALLINT | No | | DF 1 |

### laboratorio.solicitudes_examen — Orden de exámenes
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(20) | No | UQ | `SOL-000001` |
| paciente_id | INT | No | FK→clinica.pacientes | |
| medico_solicitante_id | INT | Sí | FK→clinica.medicos | |
| cita_id | INT | Sí | FK→agenda.citas | |
| estado | VARCHAR(15) | No | | DF PENDIENTE_PAGO; CK PENDIENTE_PAGO, PAGADA, EN_PROCESO, COMPLETADA, ANULADA |
| prioridad | VARCHAR(8) | No | | DF NORMAL; CK NORMAL, URGENTE |
| subtotal / descuento / total | DECIMAL(10,2) | No | | CK ≥ 0, descuento ≤ subtotal, total = subtotal − descuento |
| observaciones | NVARCHAR(500) | Sí | | |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### laboratorio.solicitud_detalle — Exámenes de cada solicitud
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| solicitud_id | INT | No | FK→solicitudes_examen; UQ(solicitud, tipo) | |
| tipo_examen_id | INT | No | FK→tipos_examen | |
| precio_unitario | DECIMAL(10,2) | No | | Precio congelado; CK ≥ 0 |
| estado | VARCHAR(15) | No | | DF PENDIENTE; CK PENDIENTE, MUESTRA_TOMADA, EN_ANALISIS, COMPLETADO, ANULADO |
| codigo_muestra | VARCHAR(20) | Sí | UQf | `MUE-0000001`; CK obligatorio desde MUESTRA_TOMADA |
| fecha_toma_muestra | DATETIME2(0) | Sí | | |
| laboratorista_id | INT | Sí | FK→clinica.laboratoristas | Quien tomó la muestra |
| created_at / updated_at | DATETIME2(0) | No | | DF |

### laboratorio.resultados
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| detalle_id | INT | No | FK→solicitud_detalle, UQ | Un resultado por examen |
| laboratorista_id | INT | No | FK→laboratoristas | Quien registra |
| estado | VARCHAR(12) | No | | DF BORRADOR; CK BORRADOR, VALIDADO, PUBLICADO, CORREGIDO |
| conclusion | NVARCHAR(1000) | Sí | | |
| fecha_resultado | DATETIME2(0) | No | | DF |
| validado_por | INT | Sí | FK→laboratoristas | CK obligatorio si estado ≠ BORRADOR |
| fecha_validacion | DATETIME2(0) | Sí | | |
| version | INT | No | | DF 1; CK ≥ 1; aumenta en cada corrección |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | Control optimista en la validación |

### laboratorio.resultado_valores
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| resultado_id | INT | No | FK→resultados (CASCADE); UQ(resultado, parametro) | |
| parametro_id | INT | No | FK→parametros_examen | Debe pertenecer al tipo de examen (validado en SP) |
| valor_numerico | DECIMAL(12,4) | Sí | | |
| valor_texto | NVARCHAR(200) | Sí | | CK al menos un valor |
| fuera_rango | BIT | No | | DF 0; calculado por `sp_registrar_resultado` |

### laboratorio.reportes_pdf — Trazabilidad de PDF generados/descargados
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| tipo | VARCHAR(20) | No | | CK RESULTADO, SOLICITUD, TRATAMIENTO, ADMINISTRATIVO |
| solicitud_id | INT | Sí | FK→solicitudes_examen | |
| resultado_id | INT | Sí | FK→resultados | CK referencia obligatoria salvo ADMINISTRATIVO |
| generado_por | INT | No | FK→seguridad.usuarios | |
| accion | VARCHAR(10) | No | | DF GENERADO; CK GENERADO, DESCARGADO |
| ruta_archivo | NVARCHAR(400) | Sí | | Blob / disco |
| hash_sha256 | CHAR(64) | Sí | | Integridad del archivo |
| created_at | DATETIME2(0) | No | | DF |

---

## Esquema `pagos`

### pagos.metodos_pago
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(20) | No | UQ | CK PAYPAL_SANDBOX, TRANSFERENCIA, QR, EFECTIVO |
| nombre | NVARCHAR(80) | No | | |
| es_pasarela | BIT | No | | 1 = pasarela en línea (PayPal Sandbox); 0 = verificación manual (transferencia, QR, efectivo) |
| activo | BIT | No | | DF 1 |

### pagos.pagos — Intentos de pago
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(20) | No | UQ | `PAG-000001` |
| solicitud_id | INT | No | FK→laboratorio.solicitudes_examen; UQf si APROBADO; UQf(solicitud, metodo) si abierto | |
| paciente_id | INT | No | FK→clinica.pacientes | |
| metodo_id | INT | No | FK→metodos_pago | |
| monto | DECIMAL(10,2) | No | | CK > 0 |
| moneda | CHAR(3) | No | | DF USD |
| estado | VARCHAR(12) | No | | DF PENDIENTE; CK PENDIENTE, PROCESANDO, APROBADO, RECHAZADO, EXPIRADO, REEMBOLSADO |
| idempotency_key | VARCHAR(64) | No | UQ | Evita pagos duplicados por reintento del cliente |
| referencia_externa | VARCHAR(120) | Sí | UQf | Id de sesión/orden de la pasarela |
| url_checkout | NVARCHAR(500) | Sí | | |
| motivo_rechazo | NVARCHAR(300) | Sí | | CK obligatorio si RECHAZADO |
| fecha_expiracion | DATETIME2(0) | No | | Límite de confirmación |
| fecha_confirmacion | DATETIME2(0) | Sí | | CK obligatorio si APROBADO/REEMBOLSADO |
| created_at / updated_at | DATETIME2(0) | No | | DF |
| row_ver | ROWVERSION | No | | |

### pagos.pago_eventos — Historial de estados y webhooks
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| pago_id | INT | No | FK→pagos | |
| estado_anterior | VARCHAR(12) | Sí | | |
| estado_nuevo | VARCHAR(12) | No | | |
| origen | VARCHAR(10) | No | | CK API, WEBHOOK, POLLING, MANUAL, JOB |
| evento_externo_id | VARCHAR(120) | Sí | UQf | Idempotencia de webhooks |
| payload_json | NVARCHAR(MAX) | Sí | | CK ISJSON |
| created_at | DATETIME2(0) | No | | DF |

---

## Esquema `notificaciones`

### notificaciones.plantillas
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | INT IDENTITY | No | PK | |
| codigo | VARCHAR(40) | No | UQ | CITA_CONFIRMADA, PAGO_APROBADO, PAGO_RECHAZADO, RESULTADO_DISPONIBLE, TRATAMIENTO_ASIGNADO |
| asunto | NVARCHAR(200) | No | | Admite variables `{{...}}` |
| cuerpo_html | NVARCHAR(MAX) | No | | |
| activo | BIT | No | | DF 1 |

### notificaciones.notificaciones — Cola de correos (Resend)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| usuario_id | INT | Sí | FK→seguridad.usuarios | |
| email_destino | NVARCHAR(150) | No | | |
| plantilla_id | INT | No | FK→plantillas | |
| variables_json | NVARCHAR(MAX) | Sí | | CK ISJSON |
| canal | VARCHAR(10) | No | | DF EMAIL; CK EMAIL, SMS, PUSH |
| proveedor | VARCHAR(20) | No | | DF RESEND |
| estado | VARCHAR(10) | No | | DF PENDIENTE; CK PENDIENTE, ENVIANDO, ENVIADA, FALLIDA |
| intentos | TINYINT | No | | DF 0; reintento con backoff exponencial |
| proveedor_message_id | VARCHAR(150) | Sí | | messageId devuelto por Resend |
| ultimo_error | NVARCHAR(1000) | Sí | | |
| entidad / entidad_id | VARCHAR(20) / INT | Sí | | Origen (CITA, PAGO, RESULTADO, TRATAMIENTO) |
| programada_en | DATETIME2(0) | No | | DF |
| tomada_en / enviada_en | DATETIME2(0) | Sí | | CK enviada_en obligatorio si ENVIADA |
| created_at | DATETIME2(0) | No | | DF |

---

## Esquema `auditoria`

### auditoria.auditoria_cambios — Llenada por triggers
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | Orden para replicación incremental a MongoDB |
| tabla | VARCHAR(80) | No | | esquema.tabla |
| registro_id | INT | No | | Sin FK (se conserva aunque el registro cambie) |
| accion | CHAR(1) | No | | CK I, U, D |
| usuario_app | NVARCHAR(100) | Sí | | `SESSION_CONTEXT('usuario_id')` fijado por la API |
| instancia_api | VARCHAR(30) | Sí | | `SESSION_CONTEXT('instancia')` (api1..api4) |
| usuario_bd | NVARCHAR(128) | No | | DF SUSER_SNAME() |
| valores_antes / valores_despues | NVARCHAR(MAX) | Sí | | Fila en JSON |
| created_at | DATETIME2(3) | No | | DF |

### auditoria.log_eventos — Eventos y errores de la plataforma
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| nivel | VARCHAR(8) | No | | CK DEBUG, INFO, WARNING, ERROR, CRITICAL |
| origen | VARCHAR(30) | No | | api1..api4, sync_worker, soap, nginx |
| endpoint / metodo_http | NVARCHAR(200) / VARCHAR(7) | Sí | | |
| status_code | SMALLINT | Sí | | |
| duracion_ms | INT | Sí | | Tiempo de respuesta |
| usuario_id | INT | Sí | | |
| correlation_id | VARCHAR(64) | Sí | | Traza de una petición entre servicios |
| mensaje | NVARCHAR(1000) | No | | |
| detalle | NVARCHAR(MAX) | Sí | | Stack trace / contexto |
| created_at | DATETIME2(3) | No | | DF |

### auditoria.accesos — Intentos de login
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| usuario_id | INT | Sí | FK→seguridad.usuarios | NULL si el correo no existe |
| email | NVARCHAR(150) | No | | |
| exito | BIT | No | | |
| motivo | NVARCHAR(200) | Sí | | |
| ip / user_agent | VARCHAR(45) / NVARCHAR(300) | Sí | | |
| created_at | DATETIME2(0) | No | | DF |

### auditoria.health_status — Disponibilidad de componentes
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| componente | VARCHAR(30) | No | | AZURE_SQL, SUPABASE, MONGO, api1..api4, VM1, VM2 |
| estado | VARCHAR(10) | No | | CK UP, DEGRADED, DOWN, RECOVERED |
| latencia_ms | INT | Sí | | |
| detalle | NVARCHAR(500) | Sí | | |
| reportado_por | VARCHAR(30) | Sí | | |
| created_at | DATETIME2(3) | No | | DF |

---

## Esquema `replicacion`

### replicacion.sync_outbox — Eventos pendientes de replicar (Transactional Outbox)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | Orden incremental |
| entidad | VARCHAR(20) | No | | CK PACIENTE, CITA, PAGO, RESULTADO, TRATAMIENTO, TIPO_EXAMEN, INFO_LAB, SOLICITUD |
| entidad_id | INT | No | | |
| operacion | CHAR(1) | No | | CK I, U, D |
| payload | NVARCHAR(MAX) | No | | Documento JSON (funciones `replicacion.fn_json_*`); CK ISJSON |
| version_origen | BIGINT | Sí | | ROWVERSION de la fila origen |
| created_at | DATETIME2(3) | No | | DF |
| estado_supabase / estado_mongo | VARCHAR(10) | No | | DF PENDIENTE; CK PENDIENTE, PROCESANDO, OK, ERROR, FALLIDO, NO_APLICA |
| intentos_supabase / intentos_mongo | TINYINT | No | | DF 0 |
| error_supabase / error_mongo | NVARCHAR(1000) | Sí | | Último error |
| tomado_supabase_en / tomado_mongo_en | DATETIME2(3) | Sí | | Lease del worker (reintento si expira) |
| sync_supabase_en / sync_mongo_en | DATETIME2(3) | Sí | | Momento de confirmación |

### replicacion.sync_checkpoint — Marca de agua por destino
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| destino | VARCHAR(20) | No | PK | CK SUPABASE, MONGO, MONGO_AUDITORIA |
| ultimo_id | BIGINT | No | | DF 0; todos los ids ≤ a este valor están procesados |
| ultima_ejecucion | DATETIME2(3) | Sí | | |

### replicacion.sync_ejecuciones — Bitácora del worker (evidencia real)
| Columna | Tipo | Nulo | Clave | Restricción / descripción |
|---|---|---|---|---|
| id | BIGINT IDENTITY | No | PK | |
| destino | VARCHAR(20) | No | | CK SUPABASE, MONGO, MONGO_AUDITORIA |
| instancia_worker | VARCHAR(50) | Sí | | |
| inicio / fin | DATETIME2(3) | No / Sí | | CK fin ≥ inicio |
| leidos / exitosos / fallidos | INT | No | | CK exitosos + fallidos ≤ leidos |
| desde_outbox_id / hasta_outbox_id | BIGINT | Sí | | Rango del lote |
| estado | VARCHAR(10) | No | | CK OK, PARCIAL, ERROR, SIN_DATOS |
| mensaje | NVARCHAR(1000) | Sí | | |

---

## Secuencias
| Secuencia | Uso |
|---|---|
| agenda.seq_cita | Código `CIT-######` |
| laboratorio.seq_solicitud | Código `SOL-######` |
| laboratorio.seq_muestra | Código `MUE-#######` |
| pagos.seq_pago | Código `PAG-######` |
