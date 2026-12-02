import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Resultados publicados del paciente (en contingencia se leen desde Supabase).
class ResultadosPacientePage extends StatefulWidget {
  const ResultadosPacientePage({super.key});

  @override
  State<ResultadosPacientePage> createState() => _ResultadosPacientePageState();
}

class _ResultadosPacientePageState extends State<ResultadosPacientePage> {
  late final Future<List<Json>> _futuro = Api.i.items('/api/resultados');
  String _busqueda = '';
  String _estado = '';

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Mis resultados',
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'Aún no tiene resultados publicados.',
        builder: (c, xs) {
          final estados =
              xs
                  .map((r) => r['estado']?.toString() ?? '')
                  .where((estado) => estado.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
          final query = _busqueda.trim().toLowerCase();
          final filtrados = xs.where((r) {
            final texto =
                '${r['examen'] ?? r['examen_nombre']} '
                        '${r['solicitud_codigo']} ${r['estado']} '
                        '${fechaHora(r['fecha_validacion'] ?? r['fecha_resultado'])}'
                    .toLowerCase();
            return texto.contains(query) &&
                (_estado.isEmpty || r['estado'] == _estado);
          }).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CampoBusqueda(
                valor: _busqueda,
                hintText: 'Buscar por examen, solicitud o fecha',
                onChanged: (v) => setState(() => _busqueda = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _estado,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Estado del resultado',
                        prefixIcon: Icon(Icons.filter_list),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Todos los estados'),
                        ),
                        for (final estado in estados)
                          DropdownMenuItem(
                            value: estado,
                            child: Text(estado.replaceAll('_', ' ')),
                          ),
                      ],
                      onChanged: (v) => setState(() => _estado = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _busqueda = '';
                      _estado = '';
                    }),
                    icon: const Icon(Icons.clear_all),
                    label: const Text('Limpiar'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (filtrados.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No hay resultados que coincidan con los filtros.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final r in filtrados)
                Card(
                  child: FichaClinica(
                    leading: const CircleAvatar(
                      child: Icon(Icons.science_outlined),
                    ),
                    title: Text('${r['examen'] ?? r['examen_nombre']}'),
                    subtitle: Text(
                      'Solicitud ${r['solicitud_codigo']} · ${fechaHora(r['fecha_validacion'] ?? r['fecha_resultado'])}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EstadoChip(r['estado']),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => context.go('/resultados/${r['resultado_id']}'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
