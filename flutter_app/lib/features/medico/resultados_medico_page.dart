import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Bandeja del médico: resultados publicados, con filtro de valores fuera de rango.
class ResultadosMedicoPage extends StatefulWidget {
  const ResultadosMedicoPage({super.key});

  @override
  State<ResultadosMedicoPage> createState() => _ResultadosMedicoPageState();
}

class _ResultadosMedicoPageState extends State<ResultadosMedicoPage> {
  bool _soloAlterados = true;
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() async {
    final xs = await Api.i.items('/api/resultados', query: {if (_soloAlterados) 'fuera_rango': 'true', 'size': 100});
    return xs.where((r) => ['PUBLICADO', 'CORREGIDO'].contains(r['estado'])).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Resultados de pacientes',
      acciones: [IconButton(onPressed: () => setState(() => _futuro = _cargar()), icon: const Icon(Icons.refresh))],
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, icon: Icon(Icons.warning_amber_rounded), label: Text('Con valores alterados')),
              ButtonSegment(value: false, label: Text('Todos')),
            ],
            selected: {_soloAlterados},
            onSelectionChanged: (s) => setState(() {
              _soloAlterados = s.first;
              _futuro = _cargar();
            }),
          ),
        ),
        Expanded(
          child: Cargador<List<Json>>(
            future: _futuro,
            esVacio: (l) => l.isEmpty,
            vacio: 'No hay resultados publicados.',
            builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
              for (final r in xs)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: _soloAlterados ? Theme.of(c).colorScheme.errorContainer : null,
                      child: Icon(_soloAlterados ? Icons.warning_amber_rounded : Icons.science_outlined),
                    ),
                    title: Text('${r['paciente']} · ${r['examen']}'),
                    subtitle: Text('CI ${r['cedula']} · ${r['solicitud_codigo']} · validado ${fechaHora(r['fecha_validacion'])}'
                        '${r['medico_solicitante'] != null ? ' · solicitó ${r['medico_solicitante']}' : ''}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go('/resultados/${r['resultado_id']}'),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
