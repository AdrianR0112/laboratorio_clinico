import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Lista de trabajo del laboratorio: exámenes pagados pendientes de muestra, análisis o validación.
class TrabajoPage extends StatefulWidget {
  const TrabajoPage({super.key});

  @override
  State<TrabajoPage> createState() => _TrabajoPageState();
}

class _TrabajoPageState extends State<TrabajoPage> {
  late Future<List<Json>> _futuro = Api.i.items('/api/solicitudes/trabajo');
  final _procesando = <int>{};

  void _recargar() => setState(() => _futuro = Api.i.items('/api/solicitudes/trabajo'));

  Future<void> _muestra(Json d) async {
    setState(() => _procesando.add(d['detalle_id'] as int));
    await ejecutar(context, () async {
      final r = await Api.i.post<Map>('/api/solicitudes/detalle/${d['detalle_id']}/muestra');
      if (mounted) mostrarMensaje(context, 'Muestra registrada: ${r['codigo_muestra']}');
    });
    _procesando.remove(d['detalle_id']);
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Lista de trabajo',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Cargador<List<Json>>(
        future: _futuro,
        onReintentar: _recargar,
        esVacio: (l) => l.isEmpty,
        vacio: 'No hay exámenes pendientes. ¡Todo al día!',
        builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
          Text('${xs.length} exámenes pendientes (urgentes primero)', style: Theme.of(c).textTheme.bodySmall),
          const SizedBox(height: 8),
          for (final d in xs)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  if (d['prioridad'] == 'URGENTE')
                    Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Icon(Icons.priority_high, color: Theme.of(c).colorScheme.error)),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${d['examen']}', style: Theme.of(c).textTheme.titleMedium),
                      Text('${d['paciente']} · CI ${d['cedula']} · ${d['solicitud']}'
                          '${d['codigo_muestra'] != null ? ' · Muestra ${d['codigo_muestra']}' : ''}'),
                    ]),
                  ),
                  EstadoChip(d['estado_resultado'] ?? d['estado']),
                  const SizedBox(width: 12),
                  if (d['estado'] == 'PENDIENTE')
                    FilledButton.icon(
                      onPressed: _procesando.contains(d['detalle_id']) ? null : () => _muestra(d),
                      icon: const Icon(Icons.colorize),
                      label: const Text('Tomar muestra'),
                    )
                  else if (d['resultado_id'] == null)
                    FilledButton.icon(
                      onPressed: () => context.go('/laboratorista/resultado/${d['detalle_id']}?tipo=${d['tipo_examen_id']}'),
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Ingresar resultado'),
                    )
                  else
                    FilledButton.tonalIcon(
                      onPressed: () => context.go('/resultados/${d['resultado_id']}'),
                      icon: const Icon(Icons.fact_check),
                      label: const Text('Revisar y validar'),
                    ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
