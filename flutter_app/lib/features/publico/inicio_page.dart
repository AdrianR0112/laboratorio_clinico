import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../../theme/app_colors.dart';

const _dias = ['', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

/// Portal público: información del laboratorio, horarios y acceso.
class InicioPage extends StatefulWidget {
  const InicioPage({super.key});

  @override
  State<InicioPage> createState() => _InicioPageState();
}

class _InicioPageState extends State<InicioPage> {
  late Future<Json> _laboratorio = _cargar();

  Future<Json> _cargar() => Api.i
      .get<Map>('/api/publico/laboratorio')
      .then((m) => m.cast<String, dynamic>());

  void _recargar() => setState(() => _laboratorio = _cargar());

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final tema = Theme.of(context);
    final accesos = Wrap(spacing: 8, runSpacing: 8, children: [
      TextButton.icon(onPressed: () => context.go('/catalogo'), icon: const Icon(Icons.list_alt), label: const Text('Exámenes')),
      if (s.autenticado)
        FilledButton.icon(onPressed: () => context.go(s.rutaInicio), icon: const Icon(Icons.dashboard), label: const Text('Mi panel'))
      else ...[
        OutlinedButton(onPressed: () => context.go('/registro'), child: const Text('Crear cuenta')),
        FilledButton(onPressed: () => context.go('/login'), child: const Text('Ingresar')),
      ],
    ]);
    final compacto = MediaQuery.sizeOf(context).width < 760;
    return Scaffold(
      appBar: AppBar(
        title: const Text(nombreApp),
        actions: compacto ? null : [accesos, const SizedBox(width: 24)],
      ),
      body: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: MigasPan(items: [('Inicio', null)]),
        ),
        if (compacto) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: accesos),
        Expanded(child: Cargador<Json>(
        future: _laboratorio,
        onReintentar: _recargar,
        builder: (c, lab) => ListView(
          padding: EdgeInsets.all(compacto ? 16 : 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    padding: EdgeInsets.all(compacto ? 24 : 48),
                    decoration: BoxDecoration(
                      color: AppColors.brandDark,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.biotech, size: 48, color: AppColors.onBrand),
                      const SizedBox(height: 12),
                      Text('${lab['nombre'] ?? nombreApp}', style: tema.textTheme.headlineLarge?.copyWith(color: AppColors.onPrimary, fontSize: compacto ? 30 : 44, letterSpacing: -1)),
                      const SizedBox(height: 8),
                      Text('${lab['descripcion'] ?? ''}', style: tema.textTheme.bodyLarge?.copyWith(color: AppColors.onBrand, height: 1.6)),
                      const SizedBox(height: 28),
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        FilledButton.icon(
                            onPressed: () => context.go(s.autenticado ? '/paciente/reservar' : '/login?volver=/paciente/reservar'),
                            icon: const Icon(Icons.event_available),
                            label: const Text('Reservar una cita')),
                        OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: AppColors.onPrimary, side: const BorderSide(color: AppColors.onBrand)),
                            onPressed: () => context.go(s.autenticado ? '/paciente/resultados' : '/login?volver=/paciente/resultados'),
                            icon: const Icon(Icons.science_outlined),
                            label: const Text('Consultar mis resultados')),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  LayoutBuilder(builder: (context, bounds) => Wrap(spacing: 24, runSpacing: 0, children: [
                    SizedBox(
                      width: bounds.maxWidth >= 760 ? (bounds.maxWidth - 24) / 2 : bounds.maxWidth,
                      child: Seccion(
                        titulo: 'Contacto',
                        child: Column(children: [
                          Dato('Dirección', '${lab['direccion'] ?? '—'}'),
                          Dato('Teléfono', '${lab['telefono'] ?? '—'}'),
                          Dato('Correo', '${lab['email'] ?? '—'}'),
                          Dato('Horario', '${lab['horario_texto'] ?? '—'}'),
                        ]),
                      ),
                    ),
                    SizedBox(
                      width: bounds.maxWidth >= 760 ? (bounds.maxWidth - 24) / 2 : bounds.maxWidth,
                      child: Seccion(
                        titulo: 'Horarios de atención',
                        child: Column(children: [
                          for (final h in ((lab['horarios'] as List?) ?? const []).cast<Map>())
                            Dato(_dias[h['dia_semana'] as int], '${hora(h['hora_inicio'])} – ${hora(h['hora_fin'])}'),
                        ]),
                      ),
                    ),
                  ])),
                ]),
              ),
            ),
          ],
        ),
      )),
      ]),
    );
  }
}
