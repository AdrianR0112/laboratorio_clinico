# Sistema transaccional – Angular

Aplicación web (Angular 22 + Angular Material) para **laboratoristas, médicos y administradores**.
Consume la API Flask (`../api`) en `http://localhost:8000` (ver `src/app/core/config.ts`).

```bash
npm install
npx ng serve          # http://localhost:4200
npx ng build          # dist/angular_app (sitio estático)
```

Usuarios de prueba (contraseña `Lab2026*`): `admin@bioandes.test`, `medico1..5@bioandes.test`,
`laboratorista1..4@bioandes.test`. Los pacientes usan el portal Flutter.

| Rol | Pantallas |
|---|---|
| Laboratorista | Lista de trabajo (urgentes primero, toma de muestra), formulario de resultados generado por parámetros con alerta de fuera de rango, validar/publicar, corrección versionada, resultados por validar, agenda del día (confirmar/atendida/no asistió), verificación de transferencias/QR con el comprobante reportado por el paciente, ficha del paciente, reportes de producción, citas, exámenes y fuera de rango |
| Médico | Resultados con valores alterados, observaciones, pacientes (ficha con solicitudes, resultados y tratamientos), nuevas solicitudes, tratamientos con indicaciones y seguimiento, reportes de exámenes y resultados fuera de rango |
| Administrador | Tablero de indicadores, usuarios y roles (crear personal, asignar/quitar roles, activar/desactivar), **catálogo de exámenes** (categorías, exámenes, precios, preparación, activar/desactivar, parámetros con rangos; edición con `If-Match`), **reportes** (ingresos, producción, exámenes más solicitados, fuera de rango, citas; vista previa y PDF/CSV), replicación (Azure/Supabase/Mongo, ejecuciones del worker, generar franjas, expirar pagos), notificaciones (procesar cola Resend), auditoría de cambios, eventos/errores y accesos |

Todas las pantallas descargan el PDF de resultados. Endpoints consumidos por pantalla: [docs/interfaces_clientes.md](../docs/interfaces_clientes.md).

## Concurrencia y errores
- Cambios de estado de citas y validación de resultados envían `If-Match` con el `ETag` vigente; un 409 muestra
  "El registro fue modificado por otro usuario" y se recargan los datos.
- Cobros en ventanilla (efectivo, transferencia, QR) usan `Idempotency-Key`. Los pagos con PayPal se confirman solos (captura en la API).
- Interceptor HTTP: JWT, renovación automática del token (una sola a la vez) y aviso de **modo contingencia**
  cuando la API responde desde Supabase.
- Guardas de ruta por rol; un paciente que ingresa ve un aviso y no accede.

## Estructura
```
src/app/
  core/      api.service.ts, auth.service.ts, interceptors.ts, guards.ts, estado-sistema.ts, config.ts
  layout/    shell.ts (menú por rol, barra, banner de contingencia; responsivo)
  shared/    componentes.ts (estado, tabla de valores, dato), dialogos.ts (solicitud, tratamiento, seguimiento, texto, confirmar), formato.ts
  paginas/   login.ts, laboratorio.ts, resultado-form.ts, medico.ts, pacientes.ts, detalles.ts, admin.ts, catalogo.ts, reportes.ts
```
