import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';

/// Panel del paciente: próximas citas, pagos pendientes, últimos resultados y tratamientos activos.
class PanelPacientePage extends StatefulWidget {
  const PanelPacientePage({super.key});

  @override
  State<PanelPacientePage> createState() => _PanelPacientePageState();
}

class _PanelPacientePageState extends State<PanelPacientePage> {
  late Future<List<List<Json>>> _datos = _cargar();

  Future<List<List<Json>>> _cargar() => Future.wait([
        Api.i.items('/api/citas', query: {'size': 50}),
        Api.i.items('/api/solicitudes', query: {'estado': 'PENDIENTE_PAGO'}),
        Api.i.items('/api/resultados', query: {'size': 5}),
        Api.i.items('/api/tratamientos', query: {'estado': 'ACTIVO'}),
      ]);

  @override
  Widget build(BuildContext context) {
    final hoy = DateTime.now().subtract(const Duration(days: 1));
    return Estructura(
      titulo: 'Hola, ${Sesion.instancia.nombre.split(' ').first}',
      acciones: [IconButton(onPressed: () => setState(() => _datos = _cargar()), icon: const Icon(Icons.refresh))],
      child: Cargador<List<List<Json>>>(
        future: _datos,
        onReintentar: () => setState(() => _datos = _cargar()),
        builder: (c, d) {
          final citas = d[0]
              .where((x) => ['RESERVADA', 'CONFIRMADA'].contains(x['estado']) && (aFecha(x['fecha'])?.isAfter(hoy) ?? false))
              .toList()
            ..sort((a, b) => '${a['fecha']}${a['hora_inicio']}'.compareTo('${b['fecha']}${b['hora_inicio']}'));
          return ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              FilledButton.icon(onPressed: () => context.go('/paciente/reservar'), icon: const Icon(Icons.event_available), label: const Text('Reservar cita')),
              OutlinedButton.icon(onPressed: () => context.go('/paciente/solicitudes'), icon: const Icon(Icons.add_shopping_cart), label: const Text('Solicitar exámenes')),
              OutlinedButton.icon(onPressed: () => context.go('/catalogo'), icon: const Icon(Icons.list_alt), label: const Text('Catálogo')),
            ]),
            const SizedBox(height: 16),
            Seccion(
              titulo: 'Próximas citas',
              accion: TextButton(onPressed: () => context.go('/paciente/citas'), child: const Text('Ver todas')),
              child: citas.isEmpty
                  ? const Text('No tiene citas próximas.')
                  : Column(children: [
                      for (final x in citas.take(3))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.event),
                          title: Text('${fecha(x['fecha'])} · ${hora(x['hora_inicio'])}'),
                          subtitle: Text('${x['codigo']} · ${x['motivo'] ?? ''}'),
                          trailing: EstadoChip(x['estado']),
                        ),
                    ]),
            ),
            if (d[1].isNotEmpty)
              Seccion(
                titulo: 'Pagos pendientes',
                child: Column(children: [
                  for (final s in d[1])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.payments_outlined, color: Colors.orange.shade800),
                      title: Text('${s['codigo']} · ${s['total_examenes']} exámenes'),
                      subtitle: Text('Total ${dinero(s['total'])}'),
                      trailing: FilledButton.tonal(onPressed: () => context.go('/paciente/solicitudes/${s['solicitud_id']}'), child: const Text('Pagar')),
                    ),
                ]),
              ),
            Seccion(
              titulo: 'Últimos resultados',
              accion: TextButton(onPressed: () => context.go('/paciente/resultados'), child: const Text('Ver todos')),
              child: d[2].isEmpty
                  ? const Text('Aún no tiene resultados publicados.')
                  : Column(children: [
                      for (final r in d[2])
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.science_outlined),
                          title: Text('${r['examen'] ?? r['examen_nombre']}'),
                          subtitle: Text('${r['solicitud_codigo']} · ${fechaHora(r['fecha_validacion'] ?? r['fecha_resultado'])}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.go('/resultados/${r['resultado_id']}'),
                        ),
                    ]),
            ),
            Seccion(
              titulo: 'Tratamientos activos',
              child: d[3].isEmpty
                  ? const Text('No tiene tratamientos activos.')
                  : Column(children: [
                      for (final t in d[3])
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.medication_outlined),
                          title: Text('${t['diagnostico']}'),
                          subtitle: Text('Dr(a). ${t['medico'] ?? t['medico_nombre']} · desde ${fecha(t['fecha_inicio'])}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.go('/tratamientos/${t['tratamiento_id']}'),
                        ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }
}
