import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';

// ------------------------------------------------------------------ nueva solicitud de exámenes
/// Solicitud de exámenes del propio paciente (opcionalmente asociada a una cita). Devuelve la creada o null.
Future<Json?> dialogoNuevaSolicitud(BuildContext context, {int? citaId}) {
  return showDialog<Json>(
    context: context,
    builder: (_) => _NuevaSolicitud(citaId),
  );
}

Future<Json?> dialogoEditarSolicitud(BuildContext context, Json solicitud) {
  return showDialog<Json>(
    context: context,
    builder: (_) => _NuevaSolicitud(null, solicitud: solicitud),
  );
}

class _NuevaSolicitud extends StatefulWidget {
  const _NuevaSolicitud(this.citaId, {this.solicitud});
  final int? citaId;
  final Json? solicitud;

  @override
  State<_NuevaSolicitud> createState() => _NuevaSolicitudState();
}

class _NuevaSolicitudState extends State<_NuevaSolicitud> {
  final _futuro = Api.i.lista('/api/publico/examenes');
  final _sel = <int>{};
  final _form = GlobalKey<FormState>();
  final _obs = TextEditingController();
  String _filtro = '';
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    final solicitud = widget.solicitud;
    if (solicitud != null) {
      _sel.addAll(
        (solicitud['examenes'] as List)
            .cast<Map>()
            .map((e) => e['tipo_examen_id'] as int),
      );
      _obs.text = solicitud['observaciones'] as String? ?? '';
    }
  }

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.solicitud == null
            ? 'Nueva solicitud de exámenes'
            : 'Modificar solicitud de exámenes',
      ),
      content: SizedBox(
        width: 560,
        height: 520,
        child: Cargador<List<Json>>(
          future: _futuro,
          builder: (c, examenes) {
            final total = examenes
                .where((e) => _sel.contains(e['id']))
                .fold<num>(0, (a, e) => a + (e['precio'] as num));
            final xs = examenes
                .where(
                  (e) => '${e['nombre']} ${e['categoria']}'
                      .toLowerCase()
                      .contains(_filtro),
                )
                .toList();
            return Column(
              children: [
                TextField(
                  inputFormatters: [sinEmojisInputFormatter],
                  maxLength: 80,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Filtrar exámenes',
                  ),
                  onChanged: (v) => setState(() => _filtro = v.toLowerCase()),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final e in xs)
                        CheckboxListTile(
                          dense: true,
                          value: _sel.contains(e['id']),
                          onChanged: (v) {
                            if (v == true &&
                                !_sel.contains(e['id']) &&
                                _sel.length >= 20) {
                              mostrarMensaje(
                                c,
                                'Puede seleccionar hasta 20 exámenes.',
                                error: true,
                              );
                              return;
                            }
                            setState(
                              () => v == true
                                  ? _sel.add(e['id'])
                                  : _sel.remove(e['id']),
                            );
                          },
                          title: Text('${e['nombre']}'),
                          subtitle: Text(
                            '${e['categoria']}${e['requiere_ayuno'] == true ? ' · ayuno' : ''}',
                          ),
                          secondary: Text(dinero(e['precio'])),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Form(
                  key: _form,
                  child: TextFormField(
                    controller: _obs,
                    inputFormatters: [sinEmojisInputFormatter],
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Observaciones (opcional)',
                      counterText: '',
                    ),
                    validator: (v) => validarTextoOpcional(v, maximo: 500),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${_sel.length} exámenes · Total ${dinero(total)}',
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _sel.isEmpty || _enviando
              ? null
              : () async {
                  if (_form.currentState?.validate() != true) return;
                  setState(() => _enviando = true);
                  Json? r;
                  final solicitud = widget.solicitud;
                  final editar = solicitud != null;
                  await ejecutar(context, () async {
                    final cuerpo = {
                      'examenes': _sel.toList(),
                      'observaciones': _obs.text.trim().isEmpty
                          ? null
                          : _obs.text.trim(),
                      if (!editar) 'cita_id': ?widget.citaId,
                    };
                    final respuesta = editar
                        ? await Api.i.put<Map>(
                            '/api/solicitudes/${solicitud['solicitud_id']}',
                            cuerpo: cuerpo,
                          )
                        : await Api.i.post<Map>(
                            '/api/solicitudes',
                            cuerpo: cuerpo,
                          );
                    r = respuesta.cast<String, dynamic>();
                  }, exito: editar ? 'Solicitud actualizada' : 'Solicitud creada');
                  if (!context.mounted) return;
                  setState(() => _enviando = false);
                  if (r != null) Navigator.pop(context, r);
                },
          child: Text(
            widget.solicitud == null ? 'Crear solicitud' : 'Guardar cambios',
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ texto simple (observación / motivo)
Future<String?> dialogoTexto(
  BuildContext context,
  String titulo,
  String etiqueta, {
  int minimo = 3,
  int lineas = 3,
}) {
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
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: TextFormField(
            controller: c,
            inputFormatters: [sinEmojisInputFormatter],
            autofocus: true,
            maxLines: lineas,
            maxLength: 300,
            decoration: InputDecoration(labelText: etiqueta, counterText: ''),
            validator: (v) {
              final texto = (v ?? '').trim();
              if (texto.length < minimo) return 'Mínimo $minimo caracteres';
              return validarTextoOpcional(texto, maximo: 300);
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => form.currentState!.validate()
              ? Navigator.pop(ctx, c.text.trim())
              : null,
          child: const Text('Guardar'),
        ),
      ],
    ),
  ).whenComplete(c.dispose);
}
