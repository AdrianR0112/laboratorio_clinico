# Verificación contra el PDF (Fases I – VIII, entorno local)

Fecha: 28/11/2026. Arquitectura distribuida (4 APIs, Nginx, Azure LB, VMs) y Fase IX quedan para la siguiente etapa.

| Fase | Requisito | Estado | Evidencia / ubicación |
|---|---|---|---|
| I | Actores, casos de uso + diagrama, procesos, RF/RNF, riesgos | ✅ | `docs/fase1_analisis_requerimientos.md` |
| II | ER, normalización, diccionario | ✅ | `database/docs/modelo_er.md`, `database/docs/diccionario_datos.md` |
| II | Scripts de creación, restricciones, datos de prueba, SP, consultas | ✅ | `database/azure-sql/00…09` |
| II | Ejecución en Azure SQL | ✅ | `database/evidencias/despliegue_azure_*.txt` (integridad 22-a…g = 0 filas) |
| III | Sincronización Azure SQL → Supabase | ✅ | Proyecto Supabase `laboratorio-clinico`; worker (outbox) → `contingencia.fn_aplicar_evento`; conteos y versiones idénticos a Azure |
| III | Replicación → MongoDB Atlas | ✅ | Cluster0 (M0, AWS sa-east-1), BD `laboratorio_clinico` creada con `database/mongodb/colecciones.js`; 457 eventos, 623 registros de auditoría, 25 documentos de resultado y 38 de pago, idénticos a Azure — `docs/evidencias/replicacion_mongo_*.txt` |
| III | Simular caída de Azure y consultar desde Supabase | ✅ | `docs/evidencias/contingencia_*.txt` (lecturas `origen=supabase`, escritura 503, recuperación) |
| III | Incremental, consistencia, errores, trazabilidad | ✅ | `replicacion.sync_outbox` / `sync_checkpoint` / `sync_ejecuciones`, `contingencia.sync_log`, panel Admin → Replicación |
| IV | Portal público Flutter: información, citas y resultados del paciente según permisos | ✅ | `flutter_app/` exclusivo para pacientes (cuentas de personal rechazadas); menú y rutas por permisos del JWT (`citas:crear`, `pagos:crear`, `resultados:descargar_pdf`…) |
| IV | Sistema transaccional Angular: exámenes, resultados, tratamientos, usuarios y reportes | ✅ | `angular_app/` (laboratoristas, médicos y administradores; pacientes rechazados): catálogo de exámenes y parámetros (`/api/catalogo`), reportes PDF/CSV (`/api/reportes`) |
| IV | Interfaces definidas y documentadas | ✅ | `docs/interfaces_clientes.md` (endpoint, rol/permiso y cabeceras por pantalla), `docs/servicios/openapi.json`, `docs/servicios/laboratorio.wsdl` |
| V | APIs Flask en Docker, conexión Azure, contingencia Supabase | ✅ (1 instancia) | `api/` — 4 instancias + Nginx + Azure LB pendientes |
| VI | Concurrencia con y sin protección | ✅ | `docs/evidencias/concurrencia_comparativa_*.txt` (sin control: 10 citas en 1 cupo; con control: 1 éxito + 9×50010) |
| VII | REST (citas, pagos, resultados, tratamientos, notificaciones) | ✅ | `docs/servicios/openapi.json`, Swagger `/docs`, `docs/evidencias/smoke_test_*.txt` (34 verificaciones) |
| VII | SOAP + WSDL + cliente independiente | ✅ | `docs/servicios/laboratorio.wsdl`, `docs/evidencias/cliente_soap_*.txt` |
| VIII | Correo (Resend) | ✅ | Cola + worker; envío real verificado (notificación #101 ENVIADA con id de mensaje de Resend). Las direcciones de prueba `.test` no se envían |
| VIII | Pagos sandbox: solicitud, confirmación, actualización, notificación, rechazo | ✅ | **PayPal Sandbox real** (orden, aprobación del comprador, captura en el servidor, cancelación, polling; pago PAG-000035 aprobado con captura en sandbox), transferencia bancaria y QR con comprobante verificado por el laboratorio, efectivo en ventanilla, expiración; `docs/evidencias/smoke_test_*.txt` (42 verificaciones) |
