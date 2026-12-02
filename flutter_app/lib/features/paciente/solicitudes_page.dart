import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import 'dialogos.dart';

class SolicitudesPage extends StatefulWidget {
  const SolicitudesPage({super.key});

  @override
  State<SolicitudesPage> createState() => _SolicitudesPageState();
}

class _SolicitudesPageState extends State<SolicitudesPage> {
  late final Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() async {
    final solicitudes = await Api.i.items('/api/solicitudes');
    return solicitudes.where((s) => s['estado'] != 'ANULADA').toList();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Solicitudes y pagos',
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Nueva solicitud'),
        onPressed: () async {
          final s = await dialogoNuevaSolicitud(context);
          if (s != null && context.mounted) context.go('/paciente/solicitudes/${s['solicitud_id']}');
        },
      ),
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'No tiene solicitudes de exámenes. Cree una para pagar y realizarse sus exámenes.',
        builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final s in xs)
            Card(
              child: FichaClinica(
                leading: const Icon(Icons.receipt_long),
                title: Text('${s['codigo']} · ${s['total_examenes']} examen(es) · ${dinero(s['total'])}'),
                subtitle: Text('Creada ${fechaHora(s['created_at'])} · ${s['examenes_completados']}/${s['total_examenes']} completados'
                    '${s['ultimo_estado_pago'] != null ? ' · Pago: ${s['ultimo_estado_pago']}' : ''}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  EstadoChip(s['estado']),
                  const Icon(Icons.chevron_right),
                ]),
                onTap: () => context.go('/paciente/solicitudes/${s['solicitud_id']}'),
              ),
            ),
        ]),
      ),
    );
  }
}
