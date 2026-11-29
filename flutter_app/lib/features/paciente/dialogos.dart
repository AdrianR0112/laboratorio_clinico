import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

// ------------------------------------------------------------------ nueva solicitud de exámenes
/// Solicitud de exámenes del propio paciente (opcionalmente asociada a una cita). Devuelve la creada o null.
Future<Json?> dialogoNuevaSolicitud(BuildContext context, {int? citaId}) {
  return showDialog<Json>(context: context, builder: (_) => _NuevaSolicitud(citaId));
}

class _NuevaSolicitud extends StatefulWidget {
  const _NuevaSolicitud(this.citaId);
  final int? citaId;

  @override
  State<_NuevaSolicitud> createState() => _NuevaSolicitudState();
}

class _NuevaSolicitudState extends State<_NuevaSolicitud> {
  final _futuro = Api.i.lista('/api/publico/examenes');
  final _sel = <int>{};
  final _obs = TextEditingController();
  String _filtro = '';
  bool _enviando = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nueva solicitud de exámenes'),
      content: SizedBox(
        width: 560,
        height: 520,
        child: Cargador<List<Json>>(
          future: _futuro,
          builder: (c, examenes) {
            final total = examenes.where((e) => _sel.contains(e['id'])).fold<num>(0, (a, e) => a + (e['precio'] as num));
            final xs = examenes.where((e) => '${e['nombre']} ${e['categoria']}'.toLowerCase().contains(_filtro)).toList();
            return Column(children: [
              TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Filtrar exámenes'),
                  onChanged: (v) => setState(() => _filtro = v.toLowerCase())),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final e in xs)
                    CheckboxListTile(
                      dense: true,
                      value: _sel.contains(e['id']),
                      onChanged: (v) => setState(() => v! ? _sel.add(e['id']) : _sel.remove(e['id'])),
                      title: Text('${e['nombre']}'),
                      subtitle: Text('${e['categoria']}${e['requiere_ayuno'] == true ? ' · ayuno' : ''}'),
                      secondary: Text(dinero(e['precio'])),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              TextField(controller: _obs, decoration: const InputDecoration(labelText: 'Observaciones (opcional)')),
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: Text('${_sel.length} exámenes · Total ${dinero(total)}',
                  style: Theme.of(c).textTheme.titleMedium)),
            ]);
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _sel.isEmpty || _enviando
              ? null
              : () async {
                  setState(() => _enviando = true);
                  Json? r;
                  await ejecutar(context, () async {
                    r = (await Api.i.post<Map>('/api/solicitudes', cuerpo: {
                      'examenes': _sel.toList(),
                      'cita_id': ?widget.citaId,
                      if (_obs.text.trim().isNotEmpty) 'observaciones': _obs.text.trim(),
                    }))
                        .cast<String, dynamic>();
                  }, exito: 'Solicitud creada');
                  if (!context.mounted) return;
                  setState(() => _enviando = false);
                  if (r != null) Navigator.pop(context, r);
                },
          child: const Text('Crear solicitud'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ texto simple (observación / motivo)
Future<String?> dialogoTexto(BuildContext context, String titulo, String etiqueta, {int minimo = 3, int lineas = 3}) {
  final c = TextEditingController();
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 480,
        child: Form(
          key: form,
          child: TextFormField(
            controller: c,
            autofocus: true,
            maxLines: lineas,
            decoration: InputDecoration(labelText: etiqueta),
            validator: (v) => (v ?? '').trim().length < minimo ? 'Mínimo $minimo caracteres' : null,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => form.currentState!.validate() ? Navigator.pop(ctx, c.text.trim()) : null, child: const Text('Guardar')),
      ],
    ),
  );
}
