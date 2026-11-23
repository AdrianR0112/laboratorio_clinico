import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Resultados en BORRADOR pendientes de validación.
class ValidarPage extends StatefulWidget {
  const ValidarPage({super.key});

  @override
  State<ValidarPage> createState() => _ValidarPageState();
}

class _ValidarPageState extends State<ValidarPage> {
  late Future<List<Json>> _futuro = _cargar();
  Future<List<Json>> _cargar() => Api.i.items('/api/resultados', query: {'estado': 'BORRADOR'});

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Resultados por validar',
      acciones: [IconButton(onPressed: () => setState(() => _futuro = _cargar()), icon: const Icon(Icons.refresh))],
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'No hay resultados pendientes de validación.',
        builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final r in xs)
            Card(
              child: ListTile(
                leading: const Icon(Icons.pending_actions),
                title: Text('${r['examen']} · ${r['paciente']}'),
                subtitle: Text('${r['solicitud_codigo']} · registrado por ${r['laboratorista']} · ${fechaHora(r['fecha_resultado'])}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/resultados/${r['resultado_id']}'),
              ),
            ),
        ]),
      ),
    );
  }
}
