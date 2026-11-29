/// URL base de la API. Cambiar al compilar:
///   flutter build web --dart-define=API_BASE_URL=https://laboratorio.duckdns.org
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:8000');

const String nombreApp = 'Laboratorio Clínico';

/// Sistema transaccional (Angular) para laboratoristas, médicos y administradores.
const String urlSistemaTransaccional =
    String.fromEnvironment('URL_SISTEMA_TRANSACCIONAL', defaultValue: 'http://localhost:4200');

const String mensajePersonal = 'Este portal es exclusivo para pacientes. Laboratoristas, médicos y administradores '
    'ingresan al sistema transaccional: $urlSistemaTransaccional';
