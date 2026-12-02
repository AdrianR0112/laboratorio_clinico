import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Lista de tratamientos (paciente: propios; médico: todos con filtro de estado).
class ListaTratamientos extends StatefulWidget {
  const ListaTratamientos({super.key, this.filtroEstado = false});
  final bool filtroEstado;

  @override
  State<ListaTratamientos> createState() => _ListaTratamientosState();
}

class _ListaTratamientosState extends State<ListaTratamientos> {
  String? _estado;
  String _busqueda = '';
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() =>
      Api.i.items('/api/tratamientos', query: {'estado': _estado});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.filtroEstado)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: SegmentedButton<String?>(
              segments: const [
                ButtonSegment(value: null, label: Text('Todos')),
                ButtonSegment(value: 'ACTIVO', label: Text('Activos')),
                ButtonSegment(value: 'FINALIZADO', label: Text('Finalizados')),
              ],
              selected: {_estado},
              onSelectionChanged: (s) => setState(() {
                _estado = s.first;
                _futuro = _cargar();
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: CampoBusqueda(
            valor: _busqueda,
            hintText: 'Buscar por diagnóstico, médico o código CIE-10',
            onChanged: (v) => setState(() => _busqueda = v),
          ),
        ),
        Expanded(
          child: Cargador<List<Json>>(
            future: _futuro,
            esVacio: (l) => l.isEmpty,
            vacio: 'No hay tratamientos registrados.',
            builder: (c, xs) {
              final query = _busqueda.trim().toLowerCase();
              final filtrados = xs.where((t) {
                final texto =
                    '${t['diagnostico']} ${t['cie10']} ${t['medico']} '
                            '${t['medico_nombre']} ${t['paciente']} '
                            '${fecha(t['fecha_inicio'])}'
                        .toLowerCase();
                return texto.contains(query);
              }).toList();
              if (filtrados.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No hay tratamientos que coincidan con los filtros.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final t in filtrados)
                    Card(
                      child: FichaClinica(
                        leading: const CircleAvatar(
                          child: Icon(Icons.medication_outlined),
                        ),
                        title: Text(
                          '${t['diagnostico']}${t['cie10'] != null ? ' (${t['cie10']})' : ''}',
                        ),
                        subtitle: Text(
                          '${t['paciente'] != null ? '${t['paciente']} · ' : ''}Dr(a). ${t['medico'] ?? t['medico_nombre']}'
                          ' · desde ${fecha(t['fecha_inicio'])}'
                          '${t['total_indicaciones'] != null ? ' · ${t['total_indicaciones']} indicaciones' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EstadoChip(t['estado']),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: () =>
                            context.go('/tratamientos/${t['tratamiento_id']}'),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class TratamientosPacientePage extends StatelessWidget {
  const TratamientosPacientePage({super.key});

  @override
  Widget build(BuildContext context) =>
      const Estructura(titulo: 'Mis tratamientos', child: ListaTratamientos());
}
