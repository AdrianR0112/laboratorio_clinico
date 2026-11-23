import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/login_page.dart';
import '../features/auth/perfil_page.dart';
import '../features/auth/registro_page.dart';
import '../features/comun/resultado_detalle_page.dart';
import '../features/comun/tratamiento_detalle_page.dart';
import '../features/comun/pacientes_page.dart';
import '../features/laboratorista/agenda_page.dart';
import '../features/laboratorista/pagos_ventanilla_page.dart';
import '../features/laboratorista/registrar_resultado_page.dart';
import '../features/laboratorista/trabajo_page.dart';
import '../features/laboratorista/validar_page.dart';
import '../features/medico/resultados_medico_page.dart';
import '../features/medico/tratamientos_medico_page.dart';
import '../features/paciente/citas_page.dart';
import '../features/paciente/panel_paciente_page.dart';
import '../features/paciente/reservar_page.dart';
import '../features/paciente/resultados_page.dart';
import '../features/paciente/solicitud_detalle_page.dart';
import '../features/paciente/solicitudes_page.dart';
import '../features/paciente/tratamientos_page.dart';
import '../features/publico/catalogo_page.dart';
import '../features/publico/inicio_page.dart';
import 'sesion.dart';

const _publicas = {'/', '/catalogo', '/login', '/registro'};

/// Prefijos de ruta y roles que pueden acceder.
const _permisos = {
  '/paciente': {'PACIENTE'},
  '/laboratorista': {'LABORATORISTA'},
  '/medico': {'MEDICO'},
  '/pacientes': {'MEDICO', 'LABORATORISTA'},
};

int _id(GoRouterState s) => int.parse(s.pathParameters['id']!);

final router = GoRouter(
  refreshListenable: Sesion.instancia,
  redirect: (context, state) {
    final s = Sesion.instancia;
    final ruta = state.uri.path;
    final publica = _publicas.contains(ruta) || ruta.startsWith('/catalogo/');
    if (!s.autenticado) return publica ? null : '/login?volver=${Uri.encodeComponent(state.uri.toString())}';
    if (ruta == '/login' || ruta == '/registro') return s.rutaInicio;
    for (final e in _permisos.entries) {
      final coincide = ruta == e.key || ruta.startsWith('${e.key}/');
      if (coincide && !e.value.contains(s.rolPrincipal)) return s.rutaInicio;
    }
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (c, s) => const InicioPage()),
    GoRoute(path: '/catalogo', builder: (c, s) => const CatalogoPage()),
    GoRoute(path: '/catalogo/:id', builder: (c, s) => ExamenDetallePage(id: _id(s))),
    GoRoute(path: '/login', builder: (c, s) => LoginPage(volver: s.uri.queryParameters['volver'])),
    GoRoute(path: '/registro', builder: (c, s) => const RegistroPage()),
    GoRoute(path: '/perfil', builder: (c, s) => const PerfilPage()),
    GoRoute(path: '/sin-acceso', builder: (c, s) => const SinAccesoPage()),
    // Paciente
    GoRoute(path: '/paciente', builder: (c, s) => const PanelPacientePage()),
    GoRoute(path: '/paciente/reservar', builder: (c, s) => const ReservarPage()),
    GoRoute(path: '/paciente/citas', builder: (c, s) => const CitasPage()),
    GoRoute(path: '/paciente/solicitudes', builder: (c, s) => const SolicitudesPage()),
    GoRoute(path: '/paciente/solicitudes/:id', builder: (c, s) => SolicitudDetallePage(id: _id(s))),
    GoRoute(path: '/paciente/resultados', builder: (c, s) => const ResultadosPacientePage()),
    GoRoute(path: '/paciente/tratamientos', builder: (c, s) => const TratamientosPacientePage()),
    // Compartidas (el contenido se adapta al rol)
    GoRoute(path: '/resultados/:id', builder: (c, s) => ResultadoDetallePage(id: _id(s))),
    GoRoute(path: '/tratamientos/:id', builder: (c, s) => TratamientoDetallePage(id: _id(s))),
    GoRoute(path: '/solicitudes/:id', builder: (c, s) => SolicitudDetallePage(id: _id(s))),
    GoRoute(path: '/pacientes', builder: (c, s) => const PacientesPage()),
    GoRoute(path: '/pacientes/:id', builder: (c, s) => PacienteFichaPage(id: _id(s))),
    // Laboratorista
    GoRoute(path: '/laboratorista', builder: (c, s) => const TrabajoPage()),
    GoRoute(path: '/laboratorista/validar', builder: (c, s) => const ValidarPage()),
    GoRoute(path: '/laboratorista/agenda', builder: (c, s) => const AgendaPage()),
    GoRoute(path: '/laboratorista/pagos', builder: (c, s) => const PagosVentanillaPage()),
    GoRoute(
        path: '/laboratorista/resultado/:id',
        builder: (c, s) => RegistrarResultadoPage(
              detalleId: _id(s),
              tipoExamenId: int.parse(s.uri.queryParameters['tipo'] ?? '0'),
              resultadoId: int.tryParse(s.uri.queryParameters['resultado'] ?? ''),
              correccion: s.uri.queryParameters['correccion'] == '1',
            )),
    // Médico
    GoRoute(path: '/medico', builder: (c, s) => const ResultadosMedicoPage()),
    GoRoute(path: '/medico/tratamientos', builder: (c, s) => const TratamientosMedicoPage()),
  ],
  errorBuilder: (c, s) => Scaffold(
    appBar: AppBar(title: const Text('Página no encontrada')),
    body: Center(child: TextButton(onPressed: () => c.go('/'), child: const Text('Ir al inicio'))),
  ),
);

class SinAccesoPage extends StatelessWidget {
  const SinAccesoPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Acceso no disponible')),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.admin_panel_settings_outlined, size: 48),
            const SizedBox(height: 12),
            const Text('Esta aplicación es para pacientes, médicos y laboratoristas.\n'
                'La administración se realiza en el sistema transaccional (Angular).', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: () async {
                  await Sesion.instancia.cerrar();
                  if (context.mounted) context.go('/');
                },
                child: const Text('Cerrar sesión')),
          ]),
        ),
      );
}
