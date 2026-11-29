# Fase I – Investigación y análisis de requerimientos

Plataforma distribuida para la gestión de un laboratorio clínico. Todos los datos utilizados son sintéticos.

## 1. Funcionamiento general del laboratorio

Un laboratorio clínico recibe pacientes (por cita o por orden médica), cobra los exámenes, toma las muestras,
las procesa, valida los resultados y los entrega al paciente y a su médico tratante, que los interpreta y define
un tratamiento. El proceso tiene tres dimensiones:

| Dimensión | Procesos |
|---|---|
| Administrativa | Registro de pacientes, agenda de citas, facturación y pagos, gestión de personal, usuarios y permisos, reportes |
| Operativa | Recepción de la orden, toma y codificación de muestras, análisis, registro de resultados, validación, corrección con versión, entrega |
| Clínica | Revisión de resultados por el médico, observaciones, prescripción de tratamientos y seguimiento |
| Tecnológica | Disponibilidad 24/7 de resultados, replicación, auditoría, notificaciones, interoperabilidad (SOAP), seguridad |

## 2. Actores y responsabilidades

| Actor | Responsabilidades | Aplicación |
|---|---|---|
| Paciente | Registrarse, reservar/cancelar citas, solicitar exámenes, pagar, consultar resultados y tratamientos, descargar PDF | Flutter (portal) |
| Laboratorista | Gestionar agenda del día, tomar muestras, registrar y validar resultados, corregir, confirmar pagos en ventanilla | Angular / Flutter |
| Médico tratante | Revisar resultados (alertas fuera de rango), registrar observaciones, solicitar exámenes, prescribir tratamientos y seguimiento | Angular / Flutter |
| Administrador | Gestionar personal, usuarios, roles y permisos, catálogo, franjas horarias, monitorear replicación, auditoría y logs | Angular |
| Sistema externo | Consultar resultados, estado de solicitudes y disponibilidad por SOAP | Cliente SOAP |
| Pasarela de pago (sandbox) | Aprobar, capturar o rechazar pagos (retorno, consulta, webhook) | PayPal Sandbox |
| Servicio de correo | Entregar notificaciones | Resend |
| Worker de sincronización | Replicar a Supabase y MongoDB, enviar correos, expirar pagos | Proceso en Docker |

## 3. Casos de uso

```mermaid
flowchart LR
    P([Paciente]):::actor
    L([Laboratorista]):::actor
    M([Médico tratante]):::actor
    A([Administrador]):::actor
    X([Sistema externo]):::actor
    G([Pasarela de pago]):::actor

    subgraph Plataforma de laboratorio
      CU01((CU01 Registrarse))
      CU02((CU02 Iniciar sesión))
      CU03((CU03 Consultar catálogo e información))
      CU04((CU04 Reservar cita))
      CU05((CU05 Cancelar cita))
      CU06((CU06 Solicitar exámenes))
      CU07((CU07 Pagar exámenes))
      CU08((CU08 Consultar resultados / PDF))
      CU09((CU09 Consultar tratamientos))
      CU10((CU10 Gestionar agenda del día))
      CU11((CU11 Registrar muestra))
      CU12((CU12 Registrar resultado))
      CU13((CU13 Validar y publicar resultado))
      CU14((CU14 Confirmar pago en ventanilla))
      CU15((CU15 Registrar observación médica))
      CU16((CU16 Prescribir tratamiento))
      CU17((CU17 Registrar seguimiento))
      CU18((CU18 Gestionar usuarios y roles))
      CU19((CU19 Monitorear replicación y auditoría))
      CU20((CU20 Consultar por SOAP))
      CU21((CU21 Notificar por correo))
    end

    P --- CU01 & CU02 & CU03 & CU04 & CU05 & CU06 & CU07 & CU08 & CU09
    L --- CU02 & CU10 & CU11 & CU12 & CU13 & CU14 & CU06
    M --- CU02 & CU08 & CU15 & CU16 & CU17 & CU06
    A --- CU02 & CU18 & CU19
    X --- CU20
    G --- CU07
    CU04 -.include.-> CU21
    CU07 -.include.-> CU21
    CU13 -.include.-> CU21
    CU16 -.include.-> CU21
    classDef actor fill:#e8f0fe,stroke:#1f4e79
```

| CU | Actor | Precondición | Flujo principal | Postcondición / excepciones |
|---|---|---|---|---|
| CU04 Reservar cita | Paciente / Laboratorista | Sesión iniciada, franja con cupo | Elegir día y hora → el sistema bloquea la franja, valida cupo y crea la cita | Cita RESERVADA, correo de confirmación. Si otro paciente tomó el último cupo: 409 |
| CU07 Pagar | Paciente | Solicitud PENDIENTE_PAGO | Elegir medio → se registra el pago con clave de idempotencia → pasarela confirma/rechaza | APROBADO: solicitud PAGADA y correo. RECHAZADO/EXPIRADO: correo y reintento |
| CU12/13 Resultado | Laboratorista | Muestra tomada | Ingresar valores por parámetro → borrador → validar con ETag | PUBLICADO, replicado a Supabase/Mongo, correo al paciente. ETag obsoleto: 409 |
| CU08 Consultar resultados | Paciente | Resultado publicado | Ver detalle y descargar PDF | Si Azure SQL no está disponible se consulta la réplica de Supabase |
| CU16 Tratamiento | Médico | Paciente con resultados | Diagnóstico, CIE-10, indicaciones | Tratamiento ACTIVO, correo al paciente |

## 4. Procesos principales

```mermaid
sequenceDiagram
    actor Pac as Paciente
    participant App as Flutter
    participant API as API Flask
    participant SQL as Azure SQL
    participant W as Worker
    participant SB as Supabase
    participant MG as MongoDB
    Pac->>App: Reservar cita
    App->>API: POST /api/citas
    API->>SQL: sp_reservar_cita (UPDLOCK)
    SQL-->>API: cita + evento outbox + notificación
    Pac->>App: Solicitar exámenes y pagar
    App->>API: POST /api/solicitudes, POST /api/pagos (Idempotency-Key)
    API->>SQL: sp_crear_solicitud / sp_iniciar_pago / sp_confirmar_pago
    Note over API,SQL: Laboratorista: muestra → resultado → validación
    W->>SQL: sp_obtener_pendientes (outbox)
    W->>SB: fn_aplicar_evento (upsert por versión)
    W->>MG: eventos, documentos, auditoría
    W->>Pac: Correo (Resend)
    Pac->>App: Consultar resultados / PDF
```

## 5. Requerimientos funcionales

| ID | Requerimiento |
|---|---|
| RF01 | Registro de pacientes con validación de cédula, correo y contraseña segura |
| RF02 | Autenticación JWT con renovación y cierre de sesión; bloqueo tras 5 intentos fallidos |
| RF03 | Autorización por roles (paciente, laboratorista, médico, administrador) y permisos |
| RF04 | Publicar información del laboratorio, horarios y catálogo de exámenes con precios y preparación |
| RF05 | Generar franjas horarias a partir del horario de atención |
| RF06 | Reservar, cancelar y cambiar estado de citas sin sobreventa de cupos |
| RF07 | Crear solicitudes de exámenes (paciente, médico o ventanilla) con precio congelado |
| RF08 | Registrar pagos con PayPal Sandbox, transferencia bancaria o QR (efectivo en ventanilla), confirmación, rechazo y expiración |
| RF09 | Registrar toma de muestra, resultados por parámetro con detección de valores fuera de rango |
| RF10 | Validar, publicar y corregir resultados con control de versión |
| RF11 | Registrar observaciones médicas, tratamientos con indicaciones y seguimientos |
| RF12 | Generar y descargar el informe de resultados en PDF |
| RF13 | Notificar por correo citas, pagos, resultados y tratamientos |
| RF14 | Exponer un servicio SOAP con WSDL para sistemas externos |
| RF15 | Replicar la información a Supabase (contingencia) y MongoDB (documental/auditoría) |
| RF16 | Consultar resultados, citas, tratamientos y catálogo desde Supabase cuando Azure SQL no esté disponible |
| RF17 | Auditar todos los cambios (antes/después), accesos, eventos y errores |
| RF18 | Panel administrativo con indicadores, estado de replicación, auditoría y logs |

## 6. Requerimientos no funcionales

| ID | Tipo | Requerimiento | Implementación |
|---|---|---|---|
| RNF01 | Disponibilidad | Consultas críticas disponibles ante caída de la BD principal | Circuit breaker + Supabase solo lectura |
| RNF02 | Consistencia | Sin sobreventa ni doble cobro bajo concurrencia | UPDLOCK/HOLDLOCK, CHECK, índices únicos filtrados, idempotencia |
| RNF03 | Integridad | Restricciones de dominio y referenciales en BD | PK/FK/CHECK/UNIQUE, transacciones en procedimientos |
| RNF04 | Confidencialidad | Acceso mínimo y datos protegidos | JWT, roles, usuarios de BD de mínimo privilegio, RLS en Supabase, secretos en `.env` |
| RNF05 | Trazabilidad | Registro de quién cambió qué | Triggers de auditoría, SESSION_CONTEXT, logs JSON con request-id |
| RNF06 | Rendimiento | Respuesta < 3 s en operaciones comunes | Índices, conexiones reutilizadas, reintentos con backoff |
| RNF07 | Escalabilidad | Escalar horizontalmente las APIs | APIs sin estado en Docker (4 instancias y balanceo en fase posterior) |
| RNF08 | Interoperabilidad | REST/JSON y SOAP/XML documentados | OpenAPI (`/docs`) y WSDL |
| RNF09 | Mantenibilidad | Separación de responsabilidades | Esquemas y blueprints por servicio (SOA) |
| RNF10 | Usabilidad | Aplicaciones web adaptables | Flutter web y Angular con Material Design |

## 7. Análisis de riesgos

| Riesgo | Ámbito | Impacto | Mitigación implementada |
|---|---|---|---|
| Dos pacientes reservan el último cupo a la vez | Concurrencia | Sobreventa | Bloqueo de la franja en transacción, CHECK `ocupados <= capacidad`; prueba comparativa en `docs/evidencias/` |
| Webhook de pago repetido o reintento del cliente | Concurrencia / integridad | Doble cobro | `Idempotency-Key`, índice único por evento externo y por pago aprobado |
| Dos usuarios editan el mismo registro | Concurrencia | Pérdida de cambios | ETag / `If-Match` con ROWVERSION → 409 |
| Caída o pausa de Azure SQL (serverless) | Disponibilidad | Sin servicio | Reintentos (40613), circuit breaker, lecturas en Supabase |
| Fallo de la replicación | Replicación | Réplicas desactualizadas | Outbox transaccional, reintentos, estados por destino, marca de agua, bitácora de ejecuciones |
| Eventos fuera de orden | Replicación / consistencia | Sobrescribir datos nuevos | Upsert condicionado por versión (`version_origen`) |
| Robo de credenciales | Confidencialidad | Acceso indebido | Hash PBKDF2, bloqueo por intentos, refresh token revocable, mínimo privilegio en BD |
| Acceso a datos de otro paciente | Confidencialidad | Fuga de información clínica | Verificación de pertenencia en la API (404), RLS en Supabase |
| Errores de captura de resultados | Integridad | Diagnóstico erróneo | Validación de parámetros por examen, validación obligatoria, corrección con versión y auditoría |
