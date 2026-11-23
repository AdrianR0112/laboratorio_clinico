# App Flutter web – Laboratorio Clínico

Aplicación web (Flutter 3.50) para **pacientes, médicos y laboratoristas** que consume la API Flask
(`../api`). La administración queda para el sistema transaccional en Angular.

## Ejecutar

```bash
flutter pub get
flutter run -d chrome                                   # API en http://localhost:8000
flutter build web --dart-define=API_BASE_URL=https://<dominio-api>
```

La carpeta `build/web` se publica como sitio estático (Nginx).

## Funcionalidad por rol

| Rol | Pantallas |
|---|---|
| Público | Inicio (información y horarios del laboratorio), catálogo de exámenes con parámetros, registro de paciente, login |
| Paciente | Panel, reservar cita (días y horarios con cupos), mis citas (cancelar), solicitudes de exámenes, pago en sandbox (tarjetas de prueba) o por transferencia/QR, resultados (detalle y PDF), tratamientos |
| Laboratorista | Lista de trabajo (urgentes primero), toma de muestra, formulario de resultados generado según el examen (marca valores fuera de rango), validar/publicar, corrección con versión, agenda del día (confirmar/atendida/no asistió), pagos en ventanilla, pacientes (reserva y solicitud en ventanilla) |
| Médico | Resultados con valores alterados, observaciones, tratamientos con indicaciones y seguimiento (ALTA finaliza), pacientes (ficha con solicitudes, resultados y tratamientos) |

## Concurrencia y errores

- **Reserva:** si otro paciente toma el último cupo, la API responde 409; la app avisa y recarga los horarios.
- **Control optimista:** para cancelar citas, cambiar su estado y validar resultados se envía `If-Match` con el `ETag` vigente;
  si el registro cambió se muestra "El registro cambió" y se recarga.
- **Pagos:** cada intento usa una `Idempotency-Key`; los botones se deshabilitan mientras hay una petición en curso.
- **Sesión:** JWT con renovación automática (refresh token) ante un 401; si falla, se cierra la sesión.
- **Contingencia:** si la API responde con datos de Supabase (`X-Data-Source: supabase`) aparece un aviso de modo solo lectura.

## Estructura

```
lib/
  config.dart          URL de la API (--dart-define=API_BASE_URL)
  core/                api.dart (Dio + interceptores), sesion.dart, router.dart (rutas por rol), ui.dart, descarga.dart
  features/
    publico/  auth/  paciente/  laboratorista/  medico/  comun/ (detalle de resultado y tratamiento, pacientes, diálogos)
```
