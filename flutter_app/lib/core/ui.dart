import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'api.dart';
import 'sesion.dart';

// ------------------------------------------------------------------ formatos
final _fecha = DateFormat('dd/MM/yyyy');
final _fechaHora = DateFormat('dd/MM/yyyy HH:mm');
final _dinero = NumberFormat.currency(locale: 'en_US', symbol: '\$');

DateTime? aFecha(Object? v) => v == null ? null : DateTime.tryParse(v.toString());
String fecha(Object? v) => aFecha(v) == null ? '—' : _fecha.format(aFecha(v)!);
String fechaHora(Object? v) {
  final d = aFecha(v);
  if (d == null) return '—';
  // La API entrega fechas UTC sin zona: se muestran en hora local
  return _fechaHora.format(v.toString().contains('T') && !v.toString().endsWith('Z')
      ? DateTime.parse('${v}Z').toLocal()
      : d.toLocal());
}

String hora(Object? v) => v == null ? '—' : v.toString().substring(0, 5);
String dinero(Object? v) => _dinero.format((v as num?) ?? 0);
String isoFecha(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String num4(Object? v) {
  if (v == null) return '—';
  final n = (v as num).toDouble();
  return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
}

// ------------------------------------------------------------------ mensajes
void mostrarMensaje(BuildContext context, String texto, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: error ? 6 : 3),
    ));
}

void mostrarError(BuildContext context, Object e) =>
    mostrarMensaje(context, e is ApiException ? e.texto : e.toString(), error: true);

Future<bool> confirmar(BuildContext context, String titulo, String mensaje, {String accion = 'Confirmar'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(accion)),
      ],
    ),
  );
  return r ?? false;
}

/// Ejecuta una acción mostrando errores; devuelve true si tuvo éxito.
Future<bool> ejecutar(BuildContext context, Future<void> Function() accion, {String? exito}) async {
  try {
    await accion();
    if (exito != null && context.mounted) mostrarMensaje(context, exito);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) {
      if (e.conflicto && (e.codigo == 50020)) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            icon: const Icon(Icons.sync_problem),
            title: const Text('El registro cambió'),
            content: Text('${e.mensaje}\n\nSe recargarán los datos actuales.'),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
          ),
        );
      } else {
        mostrarError(context, e);
      }
    }
    return false;
  }
}

// ------------------------------------------------------------------ estados
Color colorEstado(BuildContext context, String? estado) {
  final cs = Theme.of(context).colorScheme;
  switch (estado) {
    case 'APROBADO':
    case 'PUBLICADO':
    case 'CORREGIDO':
    case 'COMPLETADA':
    case 'COMPLETADO':
    case 'ATENDIDA':
    case 'PAGADA':
    case 'CONFIRMADA':
    case 'FINALIZADO':
      return Colors.green.shade700;
    case 'RECHAZADO':
    case 'CANCELADA':
    case 'EXPIRADO':
    case 'ANULADA':
    case 'NO_ASISTIO':
    case 'SUSPENDIDO':
      return cs.error;
    case 'PENDIENTE_PAGO':
    case 'PENDIENTE':
    case 'PROCESANDO':
    case 'BORRADOR':
      return Colors.orange.shade800;
    default:
      return cs.primary;
  }
}

class EstadoChip extends StatelessWidget {
  const EstadoChip(this.estado, {super.key});
  final String? estado;

  @override
  Widget build(BuildContext context) {
    final c = colorEstado(context, estado);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
      child: Text((estado ?? '—').replaceAll('_', ' '),
          style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

/// FutureBuilder con carga, error (con reintento) y vacío.
class Cargador<T> extends StatelessWidget {
  const Cargador({super.key, required this.future, required this.builder, this.vacio, this.esVacio, this.onReintentar});
  final Future<T> future;
  final Widget Function(BuildContext, T) builder;
  final String? vacio;
  final bool Function(T)? esVacio;
  final VoidCallback? onReintentar;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
        }
        if (s.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.error_outline, size: 40, color: Theme.of(c).colorScheme.error),
                const SizedBox(height: 8),
                Text(s.error.toString(), textAlign: TextAlign.center),
                if (onReintentar != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: onReintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
                ],
              ]),
            ),
          );
        }
        final d = s.data as T;
        if (esVacio != null && esVacio!(d)) {
          return Center(
              child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(vacio ?? 'Sin registros', style: TextStyle(color: Theme.of(c).hintColor))));
        }
        return builder(c, d);
      },
    );
  }
}

class Seccion extends StatelessWidget {
  const Seccion({super.key, required this.titulo, required this.child, this.accion});
  final String titulo;
  final Widget child;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
            ?accion,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      ),
    );
  }
}

class Dato extends StatelessWidget {
  const Dato(this.etiqueta, this.valor, {super.key});
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 150, child: Text(etiqueta, style: TextStyle(color: Theme.of(context).hintColor))),
          Expanded(child: Text(valor)),
        ]),
      );
}

/// Tabla de valores de un resultado con resaltado de los fuera de rango.
class TablaValores extends StatelessWidget {
  const TablaValores(this.valores, {super.key});
  final List valores;

  @override
  Widget build(BuildContext context) {
    final rojo = Theme.of(context).colorScheme.error;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 40,
        columns: const [
          DataColumn(label: Text('Parámetro')),
          DataColumn(label: Text('Resultado')),
          DataColumn(label: Text('Unidad')),
          DataColumn(label: Text('Referencia')),
        ],
        rows: [
          for (final v in valores.cast<Map>())
            DataRow(cells: [
              DataCell(Text('${v['parametro']}')),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                Text(v['valor_numerico'] != null ? num4(v['valor_numerico']) : '${v['valor_texto'] ?? '—'}',
                    style: TextStyle(
                        color: v['fuera_rango'] == true ? rojo : null,
                        fontWeight: v['fuera_rango'] == true ? FontWeight.bold : null)),
                if (v['fuera_rango'] == true) Icon(Icons.warning_amber_rounded, size: 16, color: rojo),
              ])),
              DataCell(Text('${v['unidad'] ?? ''}')),
              DataCell(Text(v['valor_min'] != null || v['valor_max'] != null
                  ? '${num4(v['valor_min'])} – ${num4(v['valor_max'])}'
                  : '${v['referencia_texto'] ?? '—'}')),
            ]),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ estructura por rol
class Destino {
  const Destino(this.etiqueta, this.icono, this.ruta);
  final String etiqueta;
  final IconData icono;
  final String ruta;
}

const destinosPaciente = [
  Destino('Inicio', Icons.home_outlined, '/paciente'),
  Destino('Reservar cita', Icons.event_available_outlined, '/paciente/reservar'),
  Destino('Mis citas', Icons.calendar_month_outlined, '/paciente/citas'),
  Destino('Solicitudes y pagos', Icons.receipt_long_outlined, '/paciente/solicitudes'),
  Destino('Mis resultados', Icons.science_outlined, '/paciente/resultados'),
  Destino('Mis tratamientos', Icons.medication_outlined, '/paciente/tratamientos'),
];

const destinosLaboratorista = [
  Destino('Lista de trabajo', Icons.biotech_outlined, '/laboratorista'),
  Destino('Por validar', Icons.fact_check_outlined, '/laboratorista/validar'),
  Destino('Agenda', Icons.calendar_month_outlined, '/laboratorista/agenda'),
  Destino('Pagos en ventanilla', Icons.point_of_sale_outlined, '/laboratorista/pagos'),
  Destino('Pacientes', Icons.people_outline, '/pacientes'),
];

const destinosMedico = [
  Destino('Resultados', Icons.science_outlined, '/medico'),
  Destino('Pacientes', Icons.people_outline, '/pacientes'),
  Destino('Tratamientos', Icons.medication_outlined, '/medico/tratamientos'),
];

List<Destino> destinosDe(String? rol) => switch (rol) {
      'MEDICO' => destinosMedico,
      'LABORATORISTA' => destinosLaboratorista,
      'PACIENTE' => destinosPaciente,
      _ => const [],
    };

/// Estructura común: barra lateral (pantallas anchas) o menú (móvil), banner de contingencia.
class Estructura extends StatelessWidget {
  const Estructura({super.key, required this.titulo, required this.child, this.acciones, this.fab});
  final String titulo;
  final Widget child;
  final List<Widget>? acciones;
  final Widget? fab;

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final destinos = destinosDe(s.rolPrincipal);
    final ruta = GoRouterState.of(context).uri.path;
    var sel = destinos.lastIndexWhere((d) => ruta == d.ruta || (d.ruta != destinos.first.ruta && ruta.startsWith(d.ruta)));
    if (sel < 0) sel = 0;
    final ancho = MediaQuery.sizeOf(context).width >= 900;

    final cuerpo = Column(children: [
      ValueListenableBuilder<bool>(
        valueListenable: Api.i.modoContingencia,
        builder: (c, v, _) => v
            ? MaterialBanner(
                backgroundColor: Colors.amber.shade100,
                leading: const Icon(Icons.cloud_off),
                content: const Text('Modo contingencia: la base principal no está disponible. '
                    'Se muestran datos replicados en modo solo lectura.'),
                actions: [TextButton(onPressed: () => Api.i.modoContingencia.value = false, child: const Text('OK'))],
              )
            : const SizedBox.shrink(),
      ),
      Expanded(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: child),
        ),
      ),
    ]);

    final menuUsuario = PopupMenuButton<String>(
      tooltip: s.nombre,
      icon: CircleAvatar(child: Text(s.nombre.isEmpty ? '?' : s.nombre[0].toUpperCase())),
      onSelected: (v) async {
        if (v == 'perfil') context.go('/perfil');
        if (v == 'salir') {
          await Api.i.logout();
          if (context.mounted) context.go('/');
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, child: Text('${s.nombre}\n${s.rolPrincipal ?? ''}')),
        const PopupMenuItem(value: 'perfil', child: ListTile(leading: Icon(Icons.person_outline), title: Text('Mi perfil'))),
        const PopupMenuItem(value: 'salir', child: ListTile(leading: Icon(Icons.logout), title: Text('Cerrar sesión'))),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(titulo), actions: [...?acciones, menuUsuario, const SizedBox(width: 8)]),
      floatingActionButton: fab,
      drawer: ancho || destinos.isEmpty
          ? null
          : NavigationDrawer(
              selectedIndex: sel,
              onDestinationSelected: (i) {
                Navigator.pop(context);
                context.go(destinos[i].ruta);
              },
              children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(28, 16, 16, 10),
                    child: Text(nombreApp, style: Theme.of(context).textTheme.titleSmall)),
                for (final d in destinos) NavigationDrawerDestination(icon: Icon(d.icono), label: Text(d.etiqueta)),
              ],
            ),
      body: ancho && destinos.isNotEmpty
          ? Row(children: [
              NavigationRail(
                selectedIndex: sel,
                labelType: NavigationRailLabelType.all,
                onDestinationSelected: (i) => context.go(destinos[i].ruta),
                leading: const Padding(padding: EdgeInsets.only(bottom: 8), child: Icon(Icons.biotech, size: 32)),
                destinations: [
                  for (final d in destinos) NavigationRailDestination(icon: Icon(d.icono), label: Text(d.etiqueta)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: cuerpo),
            ])
          : cuerpo,
    );
  }
}
