# Interfaces entre los clientes y los servicios

Fase IV del proyecto: las dos aplicaciones cliente consumen **los mismos servicios REST** de la arquitectura
distribuida (hoy una instancia de la API Flask; luego varias detrás del balanceador) mediante interfaces
definidas y documentadas:

| Documento | Contenido |
|---|---|
| [servicios/openapi.json](servicios/openapi.json) | Contrato OpenAPI 3 de todos los endpoints REST (esquemas de entrada, códigos de error). También en vivo en `http://localhost:8000/docs` (Swagger UI) |
| [servicios/laboratorio.wsdl](servicios/laboratorio.wsdl) | Servicio SOAP (consulta de resultados y estado de pagos para sistemas externos) |
| Este documento | Qué cliente usa cada interfaz, desde qué pantalla, con qué rol/permiso y con qué cabeceras |

## Separación de clientes

| Cliente | Usuarios | Cómo se garantiza |
|---|---|---|
| **Portal público – Flutter** (`flutter_app/`) | Visitantes y **pacientes** | Solo se guarda la sesión de cuentas con rol `PACIENTE` y ficha de paciente; a una cuenta de personal se le revoca el refresh token emitido y se le indica usar el sistema transaccional. El menú y las rutas se habilitan según el claim `permisos` del JWT |
| **Sistema transaccional – Angular** (`angular_app/`) | **Laboratoristas, médicos y administradores** | Solo acepta los roles `LABORATORISTA`, `MEDICO` y `ADMIN` (un paciente ve "Sin acceso"); guardas de ruta por rol y menú por rol |
| **API Flask** (`api/`) | Ambos | Es la autoridad: valida el JWT, el rol (`@requiere`) y la pertenencia de los datos en cada petición, sin importar el cliente |

## Convenciones comunes

| Aspecto | Contrato |
|---|---|
| Autenticación | `POST /api/auth/login` → `access_token` (JWT, 15 min) + `refresh_token`; `Authorization: Bearer <jwt>` en cada petición; `POST /api/auth/refresh` renueva; `POST /api/auth/logout` revoca |
| Claims del JWT | `roles`, `permisos`, `paciente_id`, `medico_id`, `laboratorista_id`, `nombre`, `email` |
| Errores | JSON `{error, status, mensaje, codigo, detalle, request_id}`; errores de negocio de los procedimientos almacenados (`THROW 50xxx`) en `codigo` |
| Control optimista | El `GET` de un recurso editable devuelve `ETag`; la modificación envía `If-Match`. Si el registro cambió: **409** con `codigo = 50020`; sin `If-Match` donde es obligatorio: **428** |
| Idempotencia | `POST /api/pagos` exige `Idempotency-Key`; reintentos con la misma clave devuelven el mismo pago |
| Contingencia | Si Azure SQL no está disponible, las lecturas responden desde Supabase con `X-Data-Source: supabase` (ambos clientes muestran un aviso) y las escrituras responden **503** `MODO_CONTINGENCIA` |
| Trazabilidad | `X-Request-ID` en petición y respuesta; `X-Instance` identifica la instancia de la API |
| Descargas | PDF/CSV con `Content-Disposition` y `X-Content-SHA256`; se registran en `laboratorio.reportes_pdf` |

## Portal público – Flutter (pacientes)

| Pantalla | Método y endpoint | Acceso (rol / permiso) | Cabeceras / notas |
|---|---|---|---|
| Inicio | `GET /api/publico/laboratorio` | Público | Con contingencia |
| Catálogo | `GET /api/publico/examenes`, `GET /api/publico/examenes/{id}` | Público | Solo exámenes activos |
| Registro | `POST /api/auth/registro` | Público | Crea usuario + rol PACIENTE + ficha |
| Login / sesión | `POST /api/auth/login`, `/refresh`, `/logout` | Público | Rechaza cuentas sin rol PACIENTE |
| Mi perfil | `GET /api/auth/me`, `PUT /api/auth/password` | Autenticado | |
| Panel | `GET /api/citas`, `GET /api/solicitudes?estado=PENDIENTE_PAGO`, `GET /api/resultados`, `GET /api/tratamientos?estado=ACTIVO` | PACIENTE; cada bloque según `citas:ver_propias`, `pagos:ver_propios`, `resultados:ver_propios`, `tratamientos:ver_propios` | La API devuelve solo datos del propio paciente |
| Reservar consulta médica gratuita | `GET /api/citas/medicos`, `GET /api/citas/franjas?medico_id=…`, `POST /api/citas` con `medico_id` | `citas:crear` | 409 `50010` si el médico ya tiene una consulta en ese horario o se agotó el cupo del centro |
| Mis citas | `GET /api/citas`; cancelar: `GET /api/citas/{id}` + `POST /api/citas/{id}/cancelar` | `citas:ver_propias`; cancelar `citas:cancelar` | `If-Match` con el ETag de la cita |
| Solicitar exámenes | `POST /api/solicitudes` | `pagos:ver_propios` | Independiente de las citas; no acepta `cita_id` |
| Solicitudes y pagos | `GET /api/solicitudes`, `GET /api/solicitudes/{id}` | `pagos:ver_propios` | |
| Pagar con PayPal | `POST /api/pagos` (`PAYPAL_SANDBOX`) → `checkout.url` en sandbox.paypal.com → la API recibe el retorno (`/api/pagos/paypal/retorno` o `/cancelado`) y vuelve a `#/paciente/solicitudes/{id}?pago=…`; "Verificar pago": `GET /api/pagos/{id}/estado` | `pagos:crear` | `Idempotency-Key`; la captura la hace la API |
| Pagar por transferencia / QR | `POST /api/pagos`, `GET /api/pagos/{id}` (instrucciones), `GET /api/pagos/{id}/qr`, `POST /api/pagos/{id}/comprobante` | `pagos:crear` | `Idempotency-Key`; queda en verificación del laboratorio |
| Mis resultados | `GET /api/resultados`, `GET /api/resultados/{id}` | `resultados:ver_propios` | Solo publicados |
| PDF del resultado | `GET /api/resultados/{id}/pdf` | `resultados:descargar_pdf` | |
| Mis tratamientos | `GET /api/tratamientos`, `GET /api/tratamientos/{id}` | `tratamientos:ver_propios` | |

## Sistema transaccional – Angular (personal)

### Laboratorista

| Pantalla | Método y endpoint | Cabeceras / notas |
|---|---|---|
| Lista de trabajo | `GET /api/solicitudes/trabajo`, `POST /api/solicitudes/detalle/{id}/muestra` | Urgentes primero |
| Registrar resultado | `GET /api/publico/examenes/{tipo}` (parámetros), `POST /api/resultados`, `GET /api/resultados/{id}` | Formulario generado por parámetros; marca fuera de rango |
| Validar y publicar / corregir | `GET /api/resultados/{id}`, `POST /api/resultados/{id}/validar` | `If-Match` obligatorio |
| Por validar | `GET /api/resultados?estado=BORRADOR` | |
| Verificación de pagos y cobro en ventanilla | `GET /api/pagos?metodo&estado`, `POST /api/pagos`, `POST /api/pagos/{id}/confirmar-manual` | Transferencias/QR con comprobante reportado; efectivo con `Idempotency-Key` |

### Médico tratante

| Pantalla | Método y endpoint | Notas |
|---|---|---|
| Agenda médica propia | `GET /api/citas`, `GET /api/citas/{id}`, `PATCH /api/citas/{id}/estado` | Solo el médico asignado inicia y finaliza su consulta. `If-Match` obligatorio; sin cobro ni muestras |
| Resultados | `GET /api/resultados` (filtro fuera de rango) | |
| Observación médica | `POST /api/resultados/{id}/observaciones` | Notifica al paciente |
| Solicitud de exámenes | `POST /api/solicitudes` (con `paciente_id`, prioridad) | |
| Tratamientos | `GET /api/tratamientos`, `POST /api/tratamientos`, `POST /api/tratamientos/{id}/seguimientos` | Indicaciones y seguimiento (ALTA finaliza) |

### Compartidas (laboratorista, médico y administrador)

| Pantalla | Método y endpoint |
|---|---|
| Pacientes / ficha | `GET /api/pacientes`, `GET /api/pacientes/{id}`, `GET /api/solicitudes`, `GET /api/resultados`, `GET /api/tratamientos` (por `paciente_id`) |
| Detalle de resultado, solicitud y tratamiento | `GET /api/resultados/{id}`, `GET /api/resultados/{id}/pdf`, `GET /api/solicitudes/{id}`, `GET /api/tratamientos/{id}` |
| Reportes | `GET /api/reportes`, `GET /api/reportes/{clave}?desde&hasta&formato=json\|csv\|pdf` (cada rol ve los suyos) |

### Administrador

| Pantalla | Método y endpoint | Notas |
|---|---|---|
| Tablero | `GET /api/admin/dashboard` | Indicadores |
| Agenda médica y asignación | `GET /api/citas`, `GET /api/citas/{id}`, `PUT /api/citas/{id}/medico` | Asignar médico con `If-Match`; el administrador no registra la atención clínica |
| Usuarios y roles | `GET /api/usuarios`, `GET /api/usuarios/catalogos`, `POST /api/usuarios/personal`, `PUT /api/usuarios/{id}/roles`, `PATCH /api/usuarios/{id}/estado` | Desactivar revoca sesiones |
| **Catálogo de exámenes** | `GET /api/catalogo/categorias`, `POST /api/catalogo/categorias`, `PUT /api/catalogo/categorias/{id}` | Permiso `examenes:catalogo` |
| | `GET /api/catalogo/examenes?buscar&categoria_id&activo`, `GET /api/catalogo/examenes/{id}` | Incluye inactivos; el detalle devuelve `ETag` |
| | `POST /api/catalogo/examenes`, `PUT /api/catalogo/examenes/{id}` | `PUT` con `If-Match` obligatorio; 409 `50071` código duplicado |
| | `POST /api/catalogo/examenes/{id}/parametros`, `PUT …/parametros/{pid}`, `DELETE …/parametros/{pid}` | 409 `50074` si el parámetro ya tiene resultados |
| **Reportes** | `GET /api/reportes/{clave}` con `ingresos`, `produccion-laboratorio`, `examenes-mas-solicitados`, `resultados-fuera-de-rango`, `citas` | Vista previa JSON y descarga PDF/CSV |
| Replicación y operación | `GET /api/admin/replicacion`, `GET /health/ready`, `POST /api/citas/franjas/generar`, `POST /api/pagos/expirar` | |
| Notificaciones | `GET /api/notificaciones`, `POST /api/notificaciones/procesar` | Cola de correos (Resend) |
| Auditoría y logs | `GET /api/admin/auditoria`, `GET /api/admin/logs`, `GET /api/admin/accesos` | |

### Reportes por rol

| Reporte | ADMIN | LABORATORISTA | MÉDICO |
|---|:-:|:-:|:-:|
| Ingresos por día y método de pago | ✅ | | |
| Producción del laboratorio por laboratorista | ✅ | ✅ | |
| Exámenes más solicitados | ✅ | ✅ | ✅ |
| Resultados con valores fuera de rango | ✅ | ✅ | ✅ |
| Citas por día y estado | ✅ | ✅ | |

## Escrituras del catálogo y replicación

El usuario de base de datos de la API (`app_api`) no tiene permisos de escritura directa sobre las tablas: el
catálogo se modifica solo con `laboratorio.sp_guardar_categoria_examen`, `sp_guardar_tipo_examen` (ROWVERSION
para `If-Match`), `sp_guardar_parametro_examen` y `sp_eliminar_parametro_examen`. Los triggers existentes registran
la auditoría y publican el `TIPO_EXAMEN` completo en `replicacion.sync_outbox`, desde donde el worker lo replica a
Supabase (consulta del catálogo en contingencia) y a MongoDB.
