# laboratorio_clinico

Plataforma distribuida para la gestión de un laboratorio clínico — Proyecto Final Integrador de
Aplicaciones Distribuidas. Todos los datos son ficticios/sintéticos.

| Carpeta | Contenido |
|---|---|
| [database/](database/) | Azure SQL (esquema, procedimientos, triggers de auditoría y outbox, datos de prueba, pruebas de concurrencia), Supabase (contingencia de solo lectura), MongoDB Atlas, modelo ER y diccionario de datos |
| [api/](api/) | API Flask REST + SOAP (JWT, roles, concurrencia, pagos sandbox, correos con Resend, PDF) y worker de replicación, en Docker |
| [flutter_app/](flutter_app/) | Portal público Flutter web **exclusivo para pacientes** (información, citas, pagos, resultados y tratamientos según permisos) |
| [angular_app/](angular_app/) | Sistema transaccional Angular para laboratoristas, médicos y administradores (exámenes, resultados, tratamientos, usuarios, catálogo y reportes) |
| [docs/](docs/) | Fase I (requerimientos y casos de uso), arquitectura, [interfaces por cliente](docs/interfaces_clientes.md), verificación por fases, OpenAPI/WSDL y evidencias |

## Puesta en marcha

1. Base de datos: `database/desplegar_azure.sh` (ver [database/README.md](database/README.md)).
2. API: copiar `api/.env.example` a `api/.env`, completar y ejecutar `docker compose up -d --build` en `api/`
   (ver [api/README.md](api/README.md)).
3. App pacientes: `flutter run -d chrome` en `flutter_app/` (ver [flutter_app/README.md](flutter_app/README.md)).
4. Sistema transaccional: `npm install && npx ng serve` en `angular_app/` → http://localhost:4200.

Estado de cumplimiento: [docs/verificacion_fases.md](docs/verificacion_fases.md).

Las credenciales reales (`.env`) no se incluyen en el repositorio.
