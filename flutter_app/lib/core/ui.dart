import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../theme/app_colors.dart';
import 'api.dart';
import 'sesion.dart';

// ------------------------------------------------------------------ formatos
final _fecha = DateFormat('dd/MM/yyyy');
final _fechaHora = DateFormat('dd/MM/yyyy HH:mm');
final _dinero = NumberFormat.currency(locale: 'en_US', symbol: '\$');

DateTime? aFecha(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
String fecha(Object? v) => aFecha(v) == null ? '—' : _fecha.format(aFecha(v)!);
String fechaHora(Object? v) {
  final d = aFecha(v);
  if (d == null) return '—';
  // La API entrega fechas UTC sin zona: se muestran en hora local
  return _fechaHora.format(
    v.toString().contains('T') && !v.toString().endsWith('Z')
        ? DateTime.parse('${v}Z').toLocal()
        : d.toLocal(),
  );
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
    ..showSnackBar(
      SnackBar(
        content: Text(texto),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: error ? 6 : 3),
      ),
    );
}

void mostrarError(BuildContext context, Object e) => mostrarMensaje(
  context,
  e is ApiException ? e.texto : e.toString(),
  error: true,
);

Future<bool> confirmar(
  BuildContext context,
  String titulo,
  String mensaje, {
  String accion = 'Confirmar',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(accion),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Ejecuta una acción mostrando errores; devuelve true si tuvo éxito.
Future<bool> ejecutar(
  BuildContext context,
  Future<void> Function() accion, {
  String? exito,
}) async {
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
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Entendido'),
              ),
            ],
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
      return AppColors.badgeGreen;
    case 'RECHAZADO':
    case 'CANCELADA':
    case 'EXPIRADO':
    case 'ANULADA':
    case 'NO_ASISTIO':
    case 'SUSPENDIDO':
      return AppColors.badgeRed;
    case 'PENDIENTE_PAGO':
    case 'PENDIENTE':
    case 'PROCESANDO':
    case 'BORRADOR':
      return AppColors.badgeAmber;
    default:
      return AppColors.badgeBlue;
  }
}

Color fondoEstado(String? estado) {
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
      return AppColors.badgeGreenBackground;
    case 'RECHAZADO':
    case 'CANCELADA':
    case 'EXPIRADO':
    case 'ANULADA':
    case 'NO_ASISTIO':
    case 'SUSPENDIDO':
      return AppColors.badgeRedBackground;
    case 'PENDIENTE_PAGO':
    case 'PENDIENTE':
    case 'PROCESANDO':
    case 'BORRADOR':
      return AppColors.badgeAmberBackground;
    default:
      return AppColors.badgeBlueBackground;
  }
}

/// Texto de una cita para el paciente: CONFIRMADA significa que el médico inició la consulta.
String etiquetaCita(String? estado) =>
    const {
      'RESERVADA': 'RESERVADA',
      'CONFIRMADA': 'EN CONSULTA',
      'ATENDIDA': 'ATENDIDA',
      'NO_ASISTIO': 'NO ASISTIÓ',
      'CANCELADA': 'CANCELADA',
    }[estado] ??
    (estado ?? '—').replaceAll('_', ' ');

class EstadoChip extends StatelessWidget {
  const EstadoChip(this.estado, {super.key, this.texto});
  final String? estado;

  /// Texto a mostrar en lugar del código de estado (opcional).
  final String? texto;

  @override
  Widget build(BuildContext context) {
    final c = colorEstado(context, estado);
    final bg = fondoEstado(estado);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        texto ?? (estado ?? '—').replaceAll('_', ' '),
        style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12),
      ),
    );
  }
}

/// FutureBuilder con carga, error (con reintento) y vacío.
class Cargador<T> extends StatelessWidget {
  const Cargador({
    super.key,
    required this.future,
    required this.builder,
    this.vacio,
    this.esVacio,
    this.onReintentar,
  });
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
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          );
        }
        if (s.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 40,
                    color: Theme.of(c).colorScheme.error,
                  ),
                  const SizedBox(height: 8),
                  Text(s.error.toString(), textAlign: TextAlign.center),
                  if (onReintentar != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: onReintentar,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        final d = s.data as T;
        if (esVacio != null && esVacio!(d)) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.inbox_outlined,
                    size: 44,
                    color: AppColors.loginDescription,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    vacio ?? 'Sin registros',
                    textAlign: TextAlign.center,
                    style: Theme.of(c).textTheme.bodyLarge
                        ?.copyWith(color: AppColors.loginDescription),
                  ),
                ],
              ),
            ),
          );
        }
        return builder(c, d);
      },
    );
  }
}

class CampoBusqueda extends StatefulWidget {
  const CampoBusqueda({
    super.key,
    required this.valor,
    required this.onChanged,
    this.hintText = 'Buscar',
  });

  final String valor;
  final ValueChanged<String> onChanged;
  final String hintText;

  @override
  State<CampoBusqueda> createState() => _CampoBusquedaState();
}

class _CampoBusquedaState extends State<CampoBusqueda> {
  late final TextEditingController _controlador = TextEditingController(
    text: widget.valor,
  );

  @override
  void didUpdateWidget(CampoBusqueda oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.valor != widget.valor && _controlador.text != widget.valor) {
      _controlador.value = TextEditingValue(
        text: widget.valor,
        selection: TextSelection.collapsed(offset: widget.valor.length),
      );
    }
  }

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controlador,
    maxLength: 100,
    decoration: InputDecoration(
      prefixIcon: const Icon(Icons.search),
      hintText: widget.hintText,
      counterText: '',
      suffixIcon: _controlador.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpiar búsqueda',
              onPressed: () {
                _controlador.clear();
                widget.onChanged('');
                setState(() {});
              },
              icon: const Icon(Icons.clear),
            ),
    ),
    onChanged: (valor) {
      setState(() {});
      widget.onChanged(valor);
    },
  );
}

class CapaConexion extends StatelessWidget {
  const CapaConexion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: Api.i.sinConexion,
      builder: (context, sinConexion, _) => Stack(
        fit: StackFit.expand,
        children: [
          AbsorbPointer(
            absorbing: sinConexion,
            child: ExcludeSemantics(excluding: sinConexion, child: child),
          ),
          if (sinConexion) const Positioned.fill(child: PantallaSinConexion()),
        ],
      ),
    );
  }
}

class PantallaSinConexion extends StatefulWidget {
  const PantallaSinConexion({super.key});

  @override
  State<PantallaSinConexion> createState() => _PantallaSinConexionState();
}

class _PantallaSinConexionState extends State<PantallaSinConexion> {
  Timer? _reloj;
  bool _comprobando = false;
  bool _reintentando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_comprobar()),
    );
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  Future<void> _comprobar({bool manual = false}) async {
    if (_comprobando) return;
    _comprobando = true;
    if (manual) {
      setState(() {
        _reintentando = true;
        _error = null;
      });
    }
    try {
      await Api.i.verificarConexion();
    } on ApiException {
      if (manual && mounted) {
        setState(
          () => _error =
              'El servicio aún no está disponible. Inténtelo más tarde.',
        );
      }
    } finally {
      _comprobando = false;
      if (manual && mounted) setState(() => _reintentando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off,
                        size: 64,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'No se logró conectar',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'No fue posible acceder a los servicios de la aplicación. '
                        'Compruebe su conexión o inténtelo más tarde.',
                        textAlign: TextAlign.center,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _reintentando
                            ? null
                            : () => _comprobar(manual: true),
                        child: _reintentando
                            ? const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Text('Conectando...'),
                                ],
                              )
                            : const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Seccion extends StatelessWidget {
  const Seccion({
    super.key,
    required this.titulo,
    required this.child,
    this.accion,
  });
  final String titulo;
  final Widget child;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 600 ? 20 : 28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, bounds) {
                final heading = Text(
                  titulo,
                  style: Theme.of(context).textTheme.titleLarge,
                );
                if (bounds.maxWidth < 400 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.3) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      if (accion != null) ...[
                        const SizedBox(height: 8),
                        accion!,
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    if (accion != null) ...[const SizedBox(width: 16), accion!],
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class Dato extends StatelessWidget {
  const Dato(this.etiqueta, this.valor, {super.key});
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final label = Text(
        etiqueta,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.loginDescription),
      );
      final value = Text(
        valor,
        style: const TextStyle(fontWeight: FontWeight.w500, height: 1.5),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: constraints.maxWidth < 400
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [label, const SizedBox(height: 4), value],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 168, child: label),
                  Expanded(child: value),
                ],
              ),
      );
    },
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
            DataRow(
              cells: [
                DataCell(Text('${v['parametro']}')),
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        v['valor_numerico'] != null
                            ? num4(v['valor_numerico'])
                            : '${v['valor_texto'] ?? '—'}',
                        style: TextStyle(
                          color: v['fuera_rango'] == true ? rojo : null,
                          fontWeight: v['fuera_rango'] == true
                              ? FontWeight.bold
                              : null,
                        ),
                      ),
                      if (v['fuera_rango'] == true)
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: rojo,
                        ),
                    ],
                  ),
                ),
                DataCell(Text('${v['unidad'] ?? ''}')),
                DataCell(
                  Text(
                    v['valor_min'] != null || v['valor_max'] != null
                        ? '${num4(v['valor_min'])} – ${num4(v['valor_max'])}'
                        : '${v['referencia_texto'] ?? '—'}',
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ menú del paciente
class Destino {
  const Destino(this.etiqueta, this.icono, this.ruta, [this.permiso]);
  final String etiqueta;
  final IconData icono;
  final String ruta;
  final String? permiso; // permiso del rol PACIENTE que habilita la opción
}

const destinosPaciente = [
  Destino('Inicio', Icons.home_outlined, '/paciente'),
  Destino(
    'Reservar cita',
    Icons.event_available_outlined,
    '/paciente/reservar',
    'citas:crear',
  ),
  Destino(
    'Mis citas',
    Icons.calendar_month_outlined,
    '/paciente/citas',
    'citas:ver_propias',
  ),
  Destino(
    'Solicitudes y pagos',
    Icons.receipt_long_outlined,
    '/paciente/solicitudes',
    'pagos:ver_propios',
  ),
  Destino(
    'Mis resultados',
    Icons.science_outlined,
    '/paciente/resultados',
    'resultados:ver_propios',
  ),
  Destino(
    'Mis tratamientos',
    Icons.medication_outlined,
    '/paciente/tratamientos',
    'tratamientos:ver_propios',
  ),
];

/// Opciones del menú que el paciente tiene permitidas.
List<Destino> destinosPermitidos() => [
  for (final d in destinosPaciente)
    if (d.permiso == null || Sesion.instancia.puede(d.permiso!)) d,
];

List<(String, String?)> migasDeRuta(String ruta, String titulo) {
  if (ruta == '/') return const [('Inicio', null)];
  final migas = <(String, String?)>[('Inicio', '/')];
  if (ruta == '/login') return [...migas, ('Iniciar sesión', null)];
  if (ruta == '/registro') return [...migas, ('Crear cuenta', null)];
  if (ruta == '/catalogo') return [...migas, ('Catálogo de exámenes', null)];
  if (ruta.startsWith('/catalogo/')) {
    return [
      ...migas,
      ('Catálogo de exámenes', '/catalogo'),
      ('Detalle del examen', null),
    ];
  }
  if (ruta == '/paciente') return [...migas, ('Mi panel', null)];
  if (ruta.startsWith('/paciente/')) {
    migas.add(('Mi panel', '/paciente'));
    if (ruta.startsWith('/paciente/solicitudes/')) {
      return [
        ...migas,
        ('Solicitudes y pagos', '/paciente/solicitudes'),
        (titulo, null),
      ];
    }
    if (ruta.startsWith('/paciente/resultados/')) {
      return [
        ...migas,
        ('Mis resultados', '/paciente/resultados'),
        (titulo, null),
      ];
    }
    if (ruta.startsWith('/paciente/tratamientos/')) {
      return [
        ...migas,
        ('Mis tratamientos', '/paciente/tratamientos'),
        (titulo, null),
      ];
    }
    final actual = switch (ruta) {
      '/paciente/reservar' => 'Reservar cita',
      '/paciente/citas' => 'Mis citas',
      '/paciente/solicitudes' => 'Solicitudes y pagos',
      '/paciente/resultados' => 'Mis resultados',
      '/paciente/tratamientos' => 'Mis tratamientos',
      _ => titulo,
    };
    return [...migas, (actual, null)];
  }
  if (ruta.startsWith('/resultados/')) {
    return [
      ...migas,
      ('Mi panel', '/paciente'),
      ('Mis resultados', '/paciente/resultados'),
      (titulo, null),
    ];
  }
  if (ruta.startsWith('/tratamientos/')) {
    return [
      ...migas,
      ('Mi panel', '/paciente'),
      ('Mis tratamientos', '/paciente/tratamientos'),
      (titulo, null),
    ];
  }
  if (ruta == '/perfil') {
    return [...migas, ('Mi panel', '/paciente'), ('Mi perfil', null)];
  }
  if (ruta == '/sin-permiso') {
    return [
      ...migas,
      ('Mi panel', '/paciente'),
      ('Opción no disponible', null),
    ];
  }
  return [...migas, (titulo, null)];
}

class MigasPan extends StatelessWidget {
  const MigasPan({super.key, required this.items});
  final List<(String, String?)> items;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Migas de pan',
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in items.indexed) ...[
            if (entry.$1 > 0)
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textMuted,
              ),
            if (entry.$2.$2 == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  entry.$2.$1,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => context.go(entry.$2.$2!),
                child: Text(entry.$2.$1),
              ),
          ],
        ],
      ),
    ),
  );
}

/// Estructura común: barra lateral (pantallas anchas) o menú (móvil), banner de contingencia.
class Estructura extends StatelessWidget {
  const Estructura({
    super.key,
    required this.titulo,
    required this.child,
    this.acciones,
    this.fab,
  });
  final String titulo;
  final Widget child;
  final List<Widget>? acciones;
  final Widget? fab;

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final destinos = s.autenticado ? destinosPermitidos() : const <Destino>[];
    final ruta = GoRouterState.of(context).uri.path;
    var sel = destinos.lastIndexWhere(
      (d) =>
          ruta == d.ruta ||
          (d.ruta != destinos.first.ruta && ruta.startsWith(d.ruta)),
    );
    if (sel < 0) sel = 0;
    final ancho = MediaQuery.sizeOf(context).width >= 900;

    final cuerpo = Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: Api.i.modoContingencia,
          builder: (c, v, _) => v
              ? MaterialBanner(
                  backgroundColor: AppColors.noticeBackground,
                  leading: const Icon(Icons.cloud_off, color: AppColors.notice),
                  content: const Text(
                    'Modo contingencia: la base principal no está disponible. '
                    'Se muestran datos replicados en modo solo lectura.',
                    style: TextStyle(color: AppColors.notice),
                  ),
                  dividerColor: AppColors.noticeBorder,
                  actions: [
                    TextButton(
                      onPressed: () => Api.i.modoContingencia.value = false,
                      child: const Text('OK'),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: ancho ? 24 : 0,
                vertical: ancho ? 16 : 0,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: MigasPan(items: migasDeRuta(ruta, titulo)),
                    ),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final menuUsuario = PopupMenuButton<String>(
      tooltip: s.nombre,
      icon: CircleAvatar(
        backgroundColor: AppColors.appointmentsBackground,
        foregroundColor: AppColors.brandTeal,
        child: Text(s.nombre.isEmpty ? '?' : s.nombre[0].toUpperCase()),
      ),
      onSelected: (v) async {
        if (v == 'perfil') context.go('/perfil');
        if (v == 'salir') {
          await Api.i.logout();
          if (context.mounted) context.go('/');
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, child: Text('${s.nombre}\nPaciente')),
        const PopupMenuItem(
          value: 'perfil',
          child: ListTile(
            leading: Icon(Icons.person_outline),
            title: Text('Mi perfil'),
          ),
        ),
        const PopupMenuItem(
          value: 'salir',
          child: ListTile(
            leading: Icon(Icons.logout),
            title: Text('Cerrar sesión'),
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        actions: [...?acciones, menuUsuario, const SizedBox(width: 8)],
      ),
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
                  child: Text(
                    nombreApp,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                for (final d in destinos)
                  NavigationDrawerDestination(
                    icon: Icon(d.icono),
                    label: Text(d.etiqueta),
                  ),
              ],
            ),
      body: ancho && destinos.isNotEmpty
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: sel,
                  extended: MediaQuery.sizeOf(context).width >= 1200,
                  labelType: MediaQuery.sizeOf(context).width >= 1200
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  minExtendedWidth: 240,
                  onDestinationSelected: (i) => context.go(destinos[i].ruta),
                  leading: const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Icon(Icons.biotech, size: 32),
                  ),
                  destinations: [
                    for (final d in destinos)
                      NavigationRailDestination(
                        icon: Icon(d.icono),
                        label: Text(d.etiqueta),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: cuerpo),
              ],
            )
          : cuerpo,
    );
  }
}

/// Presentación adaptable de una entrada; no decide acciones ni estados.
class FichaClinica extends StatelessWidget {
  const FichaClinica({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.contentPadding,
  });
  final Widget? leading, subtitle, trailing;
  final Widget title;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final compact =
          bounds.maxWidth < 560 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DefaultTextStyle.merge(
            style: Theme.of(context).textTheme.titleMedium!,
            child: title,
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: AppColors.loginDescription, height: 1.5),
              child: subtitle!,
            ),
          ],
        ],
      );
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: contentPadding == EdgeInsets.zero
              ? const EdgeInsets.symmetric(vertical: 14)
              : contentPadding ?? const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading != null) ...[
                    IconTheme(
                      data: const IconThemeData(
                        color: AppColors.brandTeal,
                        size: 24,
                      ),
                      child: leading!,
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(child: text),
                  if (!compact && trailing != null) ...[
                    const SizedBox(width: 20),
                    trailing!,
                  ],
                ],
              ),
              if (compact && trailing != null) ...[
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: trailing!),
              ],
            ],
          ),
        ),
      );
    },
  );
}
