/// URL base de la API. Cambiar al compilar:
///   flutter build web --dart-define=API_BASE_URL=https://laboratorio.duckdns.org
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:8000');

const String nombreApp = 'Laboratorio Clínico';
