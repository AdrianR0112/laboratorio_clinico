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
  String _busqueda = '';
  String _estado = '';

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
          if (s != null && context.mounted) {
            context.go('/paciente/solicitudes/${s['solicitud_id']}');
          }
        },
      ),
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'No tiene solicitudes de exámenes. Cree una para pagar y realizarse sus exámenes.',
        builder: (c, xs) {
          final estados =
              xs
                  .map((s) => s['estado']?.toString() ?? '')
                  .where((estado) => estado.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
          final query = _busqueda.trim().toLowerCase();
          final filtradas = xs.where((s) {
            final examenes = ((s['examenes'] as List?) ?? const [])
                .map((e) => '${(e as Map)['nombre'] ?? ''}')
                .join(' ');
            final texto =
                '${s['codigo']} ${s['estado']} ${s['ultimo_estado_pago']} '
                        '$examenes ${fechaHora(s['created_at'])}'
                    .toLowerCase();
            return texto.contains(query) &&
                (_estado.isEmpty || s['estado'] == _estado);
          }).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CampoBusqueda(
                valor: _busqueda,
                hintText: 'Buscar por código, estado o pago',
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
                        labelText: 'Estado de solicitud',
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
              if (filtradas.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No hay solicitudes que coincidan con los filtros.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final s in filtradas)
                Card(
                  child: FichaClinica(
                    leading: const Icon(Icons.receipt_long),
                    title: Text(
                      '${s['codigo']} · ${s['total_examenes']} examen(es) · ${dinero(s['total'])}',
                    ),
                    subtitle: Text(
                      'Creada ${fechaHora(s['created_at'])} · ${s['examenes_completados']}/${s['total_examenes']} completados'
                      '${s['ultimo_estado_pago'] != null ? ' · Pago: ${s['ultimo_estado_pago']}' : ''}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EstadoChip(s['estado']),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => context.go(
                      '/paciente/solicitudes/${s['solicitud_id']}',
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
