import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';

// ------------------------------------------------------------------ nueva solicitud de exámenes
/// Solicitud de exámenes del propio paciente independiente de las citas. Devuelve la creada o null.
Future<Json?> dialogoNuevaSolicitud(BuildContext context) {
  return showDialog<Json>(
    context: context,
    builder: (_) => const _NuevaSolicitud(),
  );
}

Future<Json?> dialogoEditarSolicitud(BuildContext context, Json solicitud) {
  return showDialog<Json>(
    context: context,
    builder: (_) => _NuevaSolicitud(solicitud: solicitud),
  );
}

class _NuevaSolicitud extends StatefulWidget {
  const _NuevaSolicitud({this.solicitud});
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
  String _categoria = '';
  bool _soloSeleccionados = false;
  bool _soloAyuno = false;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    final solicitud = widget.solicitud;
    if (solicitud != null) {
      _sel.addAll(
        (solicitud['examenes'] as List).cast<Map>().map(
          (e) => e['tipo_examen_id'] as int,
        ),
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
            final categorias =
                examenes
                    .map((e) => '${e['categoria'] ?? ''}')
                    .where((categoria) => categoria.isNotEmpty)
                    .toSet()
                    .toList()
                  ..sort();
            final xs = examenes
                .where(
                  (e) =>
                      '${e['nombre']} ${e['categoria']}'.toLowerCase().contains(
                        _filtro.trim().toLowerCase(),
                      ) &&
                      (_categoria.isEmpty || e['categoria'] == _categoria) &&
                      (!_soloAyuno || e['requiere_ayuno'] == true) &&
                      (!_soloSeleccionados || _sel.contains(e['id'])),
                )
                .toList();
            return Column(
              children: [
                CampoBusqueda(
                  valor: _filtro,
                  hintText: 'Buscar examen o categoría',
                  onChanged: (v) => setState(() => _filtro = v),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String>(
                        initialValue: _categoria,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Categoría',
                          prefixIcon: Icon(Icons.filter_list),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Todas'),
                          ),
                          for (final categoria in categorias)
                            DropdownMenuItem(
                              value: categoria,
                              child: Text(
                                categoria,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _categoria = v ?? ''),
                      ),
                    ),
                    FilterChip(
                      label: const Text('Ayuno'),
                      selected: _soloAyuno,
                      onSelected: (v) => setState(() => _soloAyuno = v),
                    ),
                    FilterChip(
                      label: const Text('Seleccionados'),
                      selected: _soloSeleccionados,
                      onSelected: (v) => setState(() => _soloSeleccionados = v),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _filtro = '';
                        _categoria = '';
                        _soloAyuno = false;
                        _soloSeleccionados = false;
                      }),
                      child: const Text('Limpiar'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      if (xs.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No hay exámenes que coincidan con los filtros.',
                            textAlign: TextAlign.center,
                          ),
                        ),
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
                  await ejecutar(
                    context,
                    () async {
                      final cuerpo = {
                        'examenes': _sel.toList(),
                        'observaciones': _obs.text.trim().isEmpty
                            ? null
                            : _obs.text.trim(),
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
                    },
                    exito: editar
                        ? 'Solicitud actualizada'
                        : 'Solicitud creada',
                  );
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
  return showDialog<String>(
    context: context,
    builder: (_) => _TextoDialogo(
      titulo: titulo,
      etiqueta: etiqueta,
      minimo: minimo,
      lineas: lineas,
    ),
  );
}

class _TextoDialogo extends StatefulWidget {
  const _TextoDialogo({
    required this.titulo,
    required this.etiqueta,
    required this.minimo,
    required this.lineas,
  });

  final String titulo;
  final String etiqueta;
  final int minimo;
  final int lineas;

  @override
  State<_TextoDialogo> createState() => _TextoDialogoState();
}

class _TextoDialogoState extends State<_TextoDialogo> {
  final _controlador = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  void _guardar() {
    final texto = _controlador.text.trim();
    final error = texto.length < widget.minimo
        ? 'Mínimo ${widget.minimo} caracteres'
        : validarTextoOpcional(texto, maximo: 300);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, texto);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: _controlador,
          inputFormatters: [sinEmojisInputFormatter],
          autofocus: true,
          maxLines: widget.lineas,
          maxLength: 300,
          decoration: InputDecoration(
            labelText: widget.etiqueta,
            counterText: '',
            errorText: _error,
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _guardar, child: const Text('Guardar')),
      ],
    );
  }
}
