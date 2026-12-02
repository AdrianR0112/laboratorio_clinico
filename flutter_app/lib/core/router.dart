import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/login_page.dart';
import '../features/auth/perfil_page.dart';
import '../features/auth/registro_page.dart';
import '../features/paciente/citas_page.dart';
import '../features/paciente/panel_paciente_page.dart';
import '../features/paciente/reservar_page.dart';
import '../features/paciente/resultado_detalle_page.dart';
import '../features/paciente/resultados_page.dart';
import '../features/paciente/solicitud_detalle_page.dart';
import '../features/paciente/solicitudes_page.dart';
import '../features/paciente/tratamiento_detalle_page.dart';
import '../features/paciente/tratamientos_page.dart';
import '../features/publico/catalogo_page.dart';
import '../features/publico/inicio_page.dart';
import 'ui.dart';
import 'sesion.dart';

/// Portal público para pacientes. Rutas sin sesión: inicio, catálogo, login y registro.
const _publicas = {'/', '/catalogo', '/login', '/registro'};

/// Permiso (asignado al rol PACIENTE) que exige cada ruta del portal.
const permisosRuta = {
  '/paciente/reservar': 'citas:crear',
  '/paciente/citas': 'citas:ver_propias',
  '/paciente/solicitudes': 'pagos:ver_propios',
  '/paciente/resultados': 'resultados:ver_propios',
  '/resultados': 'resultados:ver_propios',
  '/paciente/tratamientos': 'tratamientos:ver_propios',
  '/tratamientos': 'tratamientos:ver_propios',
};

/// true si la sesión actual tiene el permiso que exige [ruta] (o la ruta no exige ninguno).
bool rutaPermitida(String ruta) {
  for (final e in permisosRuta.entries) {
    if (ruta == e.key || ruta.startsWith('${e.key}/')) return Sesion.instancia.puede(e.value);
  }
  return true;
}

int _id(GoRouterState s) => int.parse(s.pathParameters['id']!);

final router = GoRouter(
  refreshListenable: Sesion.instancia,
  redirect: (context, state) {
    final s = Sesion.instancia;
    final ruta = state.uri.path;
    final publica = _publicas.contains(ruta) || ruta.startsWith('/catalogo/');
    if (!s.autenticado) return publica ? null : '/login?volver=${Uri.encodeComponent(state.uri.toString())}';
    if (ruta == '/login' || ruta == '/registro') return s.rutaInicio;
    if (!rutaPermitida(ruta)) return '/sin-permiso';
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (c, s) => const InicioPage()),
    GoRoute(path: '/catalogo', builder: (c, s) => const CatalogoPage()),
    GoRoute(
      path: '/catalogo/:id',
      builder: (c, s) => ExamenDetallePage(id: _id(s)),
    ),
    GoRoute(
      path: '/login',
      builder: (c, s) => LoginPage(volver: s.uri.queryParameters['volver']),
    ),
    GoRoute(path: '/registro', builder: (c, s) => const RegistroPage()),
    GoRoute(path: '/perfil', builder: (c, s) => const PerfilPage()),
    GoRoute(path: '/sin-permiso', builder: (c, s) => const SinPermisoPage()),
    GoRoute(path: '/paciente', builder: (c, s) => const PanelPacientePage()),
    GoRoute(path: '/paciente/reservar', builder: (c, s) => const ReservarPage()),
    GoRoute(path: '/paciente/citas', builder: (c, s) => const CitasPage()),
    GoRoute(path: '/paciente/solicitudes', builder: (c, s) => const SolicitudesPage()),
    GoRoute(
      path: '/paciente/solicitudes/:id',
      builder: (c, s) => SolicitudDetallePage(id: _id(s), resultadoPago: s.uri.queryParameters['pago']),
    ),
    GoRoute(path: '/paciente/resultados', builder: (c, s) => const ResultadosPacientePage()),
    GoRoute(path: '/paciente/tratamientos', builder: (c, s) => const TratamientosPacientePage()),
    GoRoute(
      path: '/resultados/:id',
      builder: (c, s) => ResultadoDetallePage(id: _id(s)),
    ),
    GoRoute(
      path: '/tratamientos/:id',
      builder: (c, s) => TratamientoDetallePage(id: _id(s)),
    ),
  ],
  errorBuilder: (c, s) => Scaffold(
    appBar: AppBar(title: const Text('Página no encontrada')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: MigasPan(items: migasDeRuta(s.uri.path, 'Página no encontrada')),
        ),
        Expanded(
          child: Center(
            child: TextButton(onPressed: () => c.go('/'), child: const Text('Ir al inicio')),
          ),
        ),
      ],
    ),
  ),
);

class SinPermisoPage extends StatelessWidget {
  const SinPermisoPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Opción no disponible')),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: MigasPan(items: [
            ('Inicio', '/'),
            ('Mi panel', '/paciente'),
            ('Opción no disponible', null),
          ]),
        ),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'Su cuenta no tiene asignado el permiso para esta opción.\n'
                  'Comuníquese con el laboratorio si cree que es un error.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => context.go('/paciente'), child: const Text('Volver a mi panel')),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
