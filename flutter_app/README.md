# Portal público – Flutter (pacientes)

Aplicación web (Flutter 3.50) **exclusiva para pacientes**: información general del laboratorio, catálogo de
exámenes, reserva de citas, solicitudes y pagos, y acceso a sus resultados y tratamientos **según los permisos
asignados** a su rol. Consume la API Flask (`../api`).

Laboratoristas, médicos y administradores usan el **sistema transaccional Angular** (`../angular_app`,
http://localhost:4200). Si una cuenta de personal intenta ingresar aquí, la app revoca el token emitido, no guarda
la sesión y muestra el enlace al sistema transaccional.

## Ejecutar

```bash
flutter pub get
flutter run -d chrome                                   # API en http://localhost:8000
flutter build web --dart-define=API_BASE_URL=https://<dominio-api> \
                  --dart-define=URL_SISTEMA_TRANSACCIONAL=https://<dominio-angular>
```

La carpeta `build/web` se publica como sitio estático (Nginx).

Usuarios de prueba: `paciente01..25@correo.test` (contraseña `Lab2026*`) o una cuenta creada en "Crear cuenta".

## Pantallas y permisos

| Pantalla | Sin sesión | Permiso del rol PACIENTE |
|---|---|---|
| Inicio (información, horarios, contacto) | ✅ | — |
| Catálogo de exámenes y detalle con parámetros | ✅ | — |
| Registro de paciente / login | ✅ | — |
| Panel del paciente | | (secciones según los permisos de abajo) |
| Reservar cita (días y horarios con cupos) | | `citas:crear` |
| Mis citas | | `citas:ver_propias` (cancelar: `citas:cancelar`) |
| Solicitudes de exámenes y pagos (PayPal Sandbox, transferencia bancaria o QR con reporte de comprobante) | | `pagos:ver_propios` (pagar: `pagos:crear`) |
| Mis resultados y detalle | | `resultados:ver_propios` (PDF: `resultados:descargar_pdf`) |
| Mis tratamientos y detalle | | `tratamientos:ver_propios` |

Los permisos vienen en el claim `permisos` del JWT (`seguridad.rol_permiso` en Azure SQL). Las opciones sin permiso
no aparecen en el menú y sus rutas redirigen a "Opción no disponible". La API vuelve a validar el rol en cada
petición y solo devuelve datos del propio paciente.

Interfaces consumidas (endpoint por pantalla): [docs/interfaces_clientes.md](../docs/interfaces_clientes.md).

## Concurrencia y errores

- **Reserva:** si otro paciente toma el último cupo, la API responde 409; la app avisa y recarga los horarios.
- **Control optimista:** para cancelar citas se envía `If-Match` con el `ETag` vigente; si el registro cambió se
  muestra "El registro cambió" y se recarga.
- **Pagos:** cada intento usa una `Idempotency-Key`; los botones se deshabilitan mientras hay una petición en curso.
  PayPal abre sandbox.paypal.com en la misma pestaña y vuelve con `?pago=aprobado|rechazado|cancelado`; la captura la
  hace la API. Transferencia/QR muestran los datos de pago y el paciente reporta su comprobante.
- **Sesión:** JWT con renovación automática (refresh token) ante un 401; si falla, se cierra la sesión.
- **Contingencia:** si la API responde con datos de Supabase (`X-Data-Source: supabase`) aparece un aviso de modo solo lectura.

## Estructura

```
lib/
  config.dart          URL de la API y del sistema transaccional (--dart-define)
  core/                api.dart (Dio + interceptores), sesion.dart (cuenta de paciente y permisos),
                       router.dart (rutas y guardas por permiso), ui.dart, descarga.dart
  features/
    publico/   inicio y catálogo
    auth/      login, registro, perfil
    paciente/  panel, reservar, citas, solicitudes y pago, resultados, tratamientos, diálogos
```
