import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../../theme/app_colors.dart';

/// Panel del paciente: próximas citas, pagos pendientes, últimos resultados y tratamientos activos.
class PanelPacientePage extends StatefulWidget {
  const PanelPacientePage({super.key});

  @override
  State<PanelPacientePage> createState() => _PanelPacientePageState();
}

class _PanelPacientePageState extends State<PanelPacientePage> {
  late Future<List<List<Json>>> _datos = _cargar();

  final _s = Sesion.instancia;

  /// Solo se consultan los datos que el paciente tiene permitido ver.
  Future<List<Json>> _si(String permiso, String ruta, Map<String, dynamic> q) =>
      _s.puede(permiso)
      ? Api.i.items(ruta, query: q)
      : Future.value(const <Json>[]);

  Future<List<List<Json>>> _cargar() => Future.wait([
    _si('citas:ver_propias', '/api/citas', {'size': 50}),
    _si('pagos:ver_propios', '/api/solicitudes', {'estado': 'PENDIENTE_PAGO'}),
    _si('resultados:ver_propios', '/api/resultados', {'size': 5}),
    _si('tratamientos:ver_propios', '/api/tratamientos', {'estado': 'ACTIVO'}),
  ]);

  @override
  Widget build(BuildContext context) {
    final hoy = DateTime.now().subtract(const Duration(days: 1));
    return Estructura(
      titulo: 'Hola, ${Sesion.instancia.nombre.split(' ').first}',
      child: Cargador<List<List<Json>>>(
        future: _datos,
        onReintentar: () => setState(() => _datos = _cargar()),
        builder: (c, d) {
          final citas =
              d[0]
                  .where(
                    (x) =>
                        ['RESERVADA', 'CONFIRMADA'].contains(x['estado']) &&
                        (aFecha(x['fecha'])?.isAfter(hoy) ?? false),
                  )
                  .toList()
                ..sort(
                  (a, b) => '${a['fecha']}${a['hora_inicio']}'.compareTo(
                    '${b['fecha']}${b['hora_inicio']}',
                  ),
                );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (_s.puede('citas:crear'))
                    FilledButton.icon(
                      onPressed: () => context.go('/paciente/reservar'),
                      icon: const Icon(Icons.event_available),
                      label: const Text('Reservar cita'),
                    ),
                  if (_s.puede('pagos:ver_propios'))
                    OutlinedButton.icon(
                      onPressed: () => context.go('/paciente/solicitudes'),
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Solicitar exámenes'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/catalogo'),
                    icon: const Icon(Icons.list_alt),
                    label: const Text('Catálogo'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_s.puede('citas:ver_propias'))
                Seccion(
                  titulo: 'Próximas consultas médicas',
                  accion: TextButton(
                    onPressed: () => context.go('/paciente/citas'),
                    child: const Text('Ver todas'),
                  ),
                  child: citas.isEmpty
                      ? const Text('No tiene citas próximas.')
                      : Column(
                          children: [
                            for (final x in citas.take(3))
                              FichaClinica(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.event),
                                title: Text(
                                  '${fecha(x['fecha'])} · ${hora(x['hora_inicio'])}',
                                ),
                                subtitle: Text(
                                  '${x['medico'] ?? 'Médico pendiente de asignación'} · ${x['motivo'] ?? ''}',
                                ),
                                trailing: EstadoChip(
                                  x['estado'],
                                  texto: etiquetaCita(x['estado']),
                                ),
                              ),
                          ],
                        ),
                ),
              if (d[1].isNotEmpty && _s.puede('pagos:crear'))
                Seccion(
                  titulo: 'Pagos pendientes',
                  child: Column(
                    children: [
                      for (final s in d[1])
                        FichaClinica(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.payments_outlined,
                            color: AppColors.syncWarning,
                          ),
                          title: Text(
                            '${s['codigo']} · ${s['total_examenes']} exámenes',
                          ),
                          subtitle: Text('Total ${dinero(s['total'])}'),
                          trailing: FilledButton.tonal(
                            onPressed: () => context.go(
                              '/paciente/solicitudes/${s['solicitud_id']}',
                            ),
                            child: const Text('Pagar'),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_s.puede('resultados:ver_propios'))
                Seccion(
                  titulo: 'Últimos resultados',
                  accion: TextButton(
                    onPressed: () => context.go('/paciente/resultados'),
                    child: const Text('Ver todos'),
                  ),
                  child: d[2].isEmpty
                      ? const Text('Aún no tiene resultados publicados.')
                      : Column(
                          children: [
                            for (final r in d[2])
                              FichaClinica(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.science_outlined),
                                title: Text(
                                  '${r['examen'] ?? r['examen_nombre']}',
                                ),
                                subtitle: Text(
                                  '${r['solicitud_codigo']} · ${fechaHora(r['fecha_validacion'] ?? r['fecha_resultado'])}',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => context.go(
                                  '/resultados/${r['resultado_id']}',
                                ),
                              ),
                          ],
                        ),
                ),
              if (_s.puede('tratamientos:ver_propios'))
                Seccion(
                  titulo: 'Tratamientos activos',
                  child: d[3].isEmpty
                      ? const Text('No tiene tratamientos activos.')
                      : Column(
                          children: [
                            for (final t in d[3])
                              FichaClinica(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.medication_outlined),
                                title: Text('${t['diagnostico']}'),
                                subtitle: Text(
                                  'Dr(a). ${t['medico'] ?? t['medico_nombre']} · desde ${fecha(t['fecha_inicio'])}',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => context.go(
                                  '/tratamientos/${t['tratamiento_id']}',
                                ),
                              ),
                          ],
                        ),
                ),
            ],
          );
        },
      ),
    );
  }
}
