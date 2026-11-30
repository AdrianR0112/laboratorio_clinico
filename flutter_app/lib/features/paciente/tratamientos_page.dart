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
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() => Api.i.items('/api/tratamientos', query: {'estado': _estado});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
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
      Expanded(
        child: Cargador<List<Json>>(
          future: _futuro,
          esVacio: (l) => l.isEmpty,
          vacio: 'No hay tratamientos registrados.',
          builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
            for (final t in xs)
              Card(
                child: FichaClinica(
                  leading: const CircleAvatar(child: Icon(Icons.medication_outlined)),
                  title: Text('${t['diagnostico']}${t['cie10'] != null ? ' (${t['cie10']})' : ''}'),
                  subtitle: Text('${t['paciente'] != null ? '${t['paciente']} · ' : ''}Dr(a). ${t['medico'] ?? t['medico_nombre']}'
                      ' · desde ${fecha(t['fecha_inicio'])}'
                      '${t['total_indicaciones'] != null ? ' · ${t['total_indicaciones']} indicaciones' : ''}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [EstadoChip(t['estado']), const Icon(Icons.chevron_right)]),
                  onTap: () => context.go('/tratamientos/${t['tratamiento_id']}'),
                ),
              ),
          ]),
        ),
      ),
    ]);
  }
}

class TratamientosPacientePage extends StatelessWidget {
  const TratamientosPacientePage({super.key});

  @override
  Widget build(BuildContext context) => const Estructura(titulo: 'Mis tratamientos', child: ListaTratamientos());
}
