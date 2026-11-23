import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../comun/dialogos.dart';

/// Agenda del día: registra asistencia de los pacientes (control optimista con If-Match).
class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key});

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  DateTime _dia = DateTime.now();
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() async {
    final xs = await Api.i.items('/api/citas', query: {'fecha': isoFecha(_dia)});
    xs.sort((a, b) => '${a['hora_inicio']}'.compareTo('${b['hora_inicio']}'));
    return xs;
  }

  void _recargar() => setState(() => _futuro = _cargar());

  Future<void> _estado(Json c, String estado) async {
    await ejecutar(context, () async {
      final r = await Api.i.getR<Map>('/api/citas/${c['cita_id']}');
      await Api.i.patch('/api/citas/${c['cita_id']}/estado', cuerpo: {'estado': estado}, ifMatch: r.etag);
    }, exito: 'Cita ${c['codigo']}: $estado');
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Agenda',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            IconButton(onPressed: () => setState(() {
                  _dia = _dia.subtract(const Duration(days: 1));
                  _futuro = _cargar();
                }), icon: const Icon(Icons.chevron_left)),
            TextButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text(DateFormat("EEEE d 'de' MMMM", 'es').format(_dia)),
              onPressed: () async {
                final d = await showDatePicker(context: context, initialDate: _dia,
                    firstDate: DateTime.now().subtract(const Duration(days: 60)), lastDate: DateTime.now().add(const Duration(days: 60)));
                if (d != null) {
                  setState(() {
                    _dia = d;
                    _futuro = _cargar();
                  });
                }
              },
            ),
            IconButton(onPressed: () => setState(() {
                  _dia = _dia.add(const Duration(days: 1));
                  _futuro = _cargar();
                }), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
        Expanded(
          child: Cargador<List<Json>>(
            future: _futuro,
            esVacio: (l) => l.isEmpty,
            vacio: 'No hay citas para este día.',
            builder: (c, xs) => ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final x in xs)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      SizedBox(width: 64, child: Text(hora(x['hora_inicio']), style: Theme.of(c).textTheme.titleMedium)),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${x['paciente']}', style: Theme.of(c).textTheme.titleSmall),
                          Text('CI ${x['cedula']} · ${x['codigo']}${x['motivo'] != null ? ' · ${x['motivo']}' : ''}'),
                        ]),
                      ),
                      EstadoChip(x['estado']),
                      const SizedBox(width: 8),
                      PopupMenuButton<String>(
                        tooltip: 'Acciones',
                        onSelected: (v) async {
                          if (v == 'ficha') {
                            context.go('/pacientes/${x['paciente_id']}');
                          } else if (v == 'solicitud') {
                            final s = await dialogoNuevaSolicitud(context, pacienteId: x['paciente_id'] as int,
                                citaId: x['cita_id'] as int, pacienteNombre: '${x['paciente']}');
                            if (s != null && context.mounted) context.go('/solicitudes/${s['solicitud_id']}');
                          } else {
                            await _estado(x, v);
                          }
                        },
                        itemBuilder: (_) => [
                          if (x['estado'] == 'RESERVADA') const PopupMenuItem(value: 'CONFIRMADA', child: Text('Confirmar')),
                          if (['RESERVADA', 'CONFIRMADA'].contains(x['estado'])) ...[
                            const PopupMenuItem(value: 'ATENDIDA', child: Text('Marcar atendida')),
                            const PopupMenuItem(value: 'NO_ASISTIO', child: Text('No asistió')),
                            const PopupMenuItem(value: 'solicitud', child: Text('Crear solicitud de exámenes')),
                          ],
                          const PopupMenuItem(value: 'ficha', child: Text('Ver ficha del paciente')),
                        ],
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
