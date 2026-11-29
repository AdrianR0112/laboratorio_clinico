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
  late Future<List<Json>> _futuro = Api.i.items('/api/resultados');

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Mis resultados',
      acciones: [IconButton(onPressed: () => setState(() => _futuro = Api.i.items('/api/resultados')), icon: const Icon(Icons.refresh))],
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'Aún no tiene resultados publicados.',
        builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final r in xs)
            Card(
              child: FichaClinica(
                leading: const CircleAvatar(child: Icon(Icons.science_outlined)),
                title: Text('${r['examen'] ?? r['examen_nombre']}'),
                subtitle: Text('Solicitud ${r['solicitud_codigo']} · ${fechaHora(r['fecha_validacion'] ?? r['fecha_resultado'])}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [EstadoChip(r['estado']), const Icon(Icons.chevron_right)]),
                onTap: () => context.go('/resultados/${r['resultado_id']}'),
              ),
            ),
        ]),
      ),
    );
  }
}
