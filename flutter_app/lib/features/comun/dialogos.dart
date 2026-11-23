import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

// ------------------------------------------------------------------ nueva solicitud de exámenes
/// Devuelve la solicitud creada o null. [pacienteId] solo para personal; [citaId] opcional.
Future<Json?> dialogoNuevaSolicitud(BuildContext context, {int? pacienteId, int? citaId, String? pacienteNombre}) {
  return showDialog<Json>(context: context, builder: (_) => _NuevaSolicitud(pacienteId, citaId, pacienteNombre));
}

class _NuevaSolicitud extends StatefulWidget {
  const _NuevaSolicitud(this.pacienteId, this.citaId, this.pacienteNombre);
  final int? pacienteId, citaId;
  final String? pacienteNombre;

  @override
  State<_NuevaSolicitud> createState() => _NuevaSolicitudState();
}

class _NuevaSolicitudState extends State<_NuevaSolicitud> {
  final _futuro = Api.i.lista('/api/publico/examenes');
  final _sel = <int>{};
  final _obs = TextEditingController();
  String _prioridad = 'NORMAL', _filtro = '';
  bool _enviando = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Nueva solicitud de exámenes${widget.pacienteNombre != null ? '\n${widget.pacienteNombre}' : ''}'),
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
              if (widget.pacienteId != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Prioridad: '),
                  SegmentedButton<String>(
                    segments: const [ButtonSegment(value: 'NORMAL', label: Text('Normal')), ButtonSegment(value: 'URGENTE', label: Text('Urgente'))],
                    selected: {_prioridad},
                    onSelectionChanged: (s) => setState(() => _prioridad = s.first),
                  ),
                ]),
                const SizedBox(height: 8),
                TextField(controller: _obs, decoration: const InputDecoration(labelText: 'Observaciones (opcional)')),
              ],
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
                      'paciente_id': ?widget.pacienteId,
                      'cita_id': ?widget.citaId,
                      if (widget.pacienteId != null) 'prioridad': _prioridad,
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

// ------------------------------------------------------------------ nuevo tratamiento
Future<Json?> dialogoNuevoTratamiento(BuildContext context, {required int pacienteId, int? solicitudId, String? pacienteNombre}) {
  return showDialog<Json>(context: context, builder: (_) => _NuevoTratamiento(pacienteId, solicitudId, pacienteNombre));
}

class _Indicacion {
  final medicamento = TextEditingController(), dosis = TextEditingController(), frecuencia = TextEditingController(),
      duracion = TextEditingController(), notas = TextEditingController();
  String via = 'ORAL';
}

class _NuevoTratamiento extends StatefulWidget {
  const _NuevoTratamiento(this.pacienteId, this.solicitudId, this.pacienteNombre);
  final int pacienteId;
  final int? solicitudId;
  final String? pacienteNombre;

  @override
  State<_NuevoTratamiento> createState() => _NuevoTratamientoState();
}

class _NuevoTratamientoState extends State<_NuevoTratamiento> {
  final _form = GlobalKey<FormState>();
  final _diag = TextEditingController(), _cie = TextEditingController(), _desc = TextEditingController();
  final _ind = <_Indicacion>[_Indicacion()];
  DateTime? _fin;
  bool _enviando = false;

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    Json? r;
    await ejecutar(context, () async {
      r = (await Api.i.post<Map>('/api/tratamientos', cuerpo: {
        'paciente_id': widget.pacienteId,
        'solicitud_id': ?widget.solicitudId,
        'diagnostico': _diag.text.trim(),
        if (_cie.text.trim().isNotEmpty) 'cie10': _cie.text.trim().toUpperCase(),
        if (_desc.text.trim().isNotEmpty) 'descripcion': _desc.text.trim(),
        if (_fin != null) 'fecha_fin': isoFecha(_fin!),
        'indicaciones': [
          for (final i in _ind)
            if (i.medicamento.text.trim().isNotEmpty)
              {
                'medicamento': i.medicamento.text.trim(),
                'dosis': i.dosis.text.trim(),
                'frecuencia': i.frecuencia.text.trim(),
                if (int.tryParse(i.duracion.text) != null) 'duracion_dias': int.parse(i.duracion.text),
                'via': i.via,
                if (i.notas.text.trim().isNotEmpty) 'indicaciones': i.notas.text.trim(),
              }
        ],
      }))
          .cast<String, dynamic>();
    }, exito: 'Tratamiento registrado y notificado al paciente');
    if (!mounted) return;
    setState(() => _enviando = false);
    if (r != null) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    String? req(String? v) => (v ?? '').trim().isEmpty ? 'Obligatorio' : null;
    return AlertDialog(
      title: Text('Nuevo tratamiento${widget.pacienteNombre != null ? ' · ${widget.pacienteNombre}' : ''}'),
      content: SizedBox(
        width: 680,
        child: Form(
          key: _form,
          child: ListView(shrinkWrap: true, children: [
            TextFormField(controller: _diag, decoration: const InputDecoration(labelText: 'Diagnóstico'), validator: req),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _cie,
                  decoration: const InputDecoration(labelText: 'CIE-10 (opcional)', hintText: 'E11.9'),
                  validator: (v) => (v ?? '').isEmpty || RegExp(r'^[A-Za-z]\d{2}(\.\d{1,2})?$').hasMatch(v!) ? null : 'Formato A00.0',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final d = await showDatePicker(context: context, firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 365)));
                    if (d != null) setState(() => _fin = d);
                  },
                  child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Fecha fin (opcional)'),
                      child: Text(_fin == null ? '—' : fecha(_fin!.toIso8601String()))),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextFormField(controller: _desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Descripción / plan')),
            const SizedBox(height: 16),
            Row(children: [
              Text('Indicaciones', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              TextButton.icon(onPressed: () => setState(() => _ind.add(_Indicacion())), icon: const Icon(Icons.add), label: const Text('Agregar')),
            ]),
            for (final (n, i) in _ind.indexed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(children: [
                    Row(children: [
                      Expanded(flex: 3, child: TextFormField(controller: i.medicamento, decoration: const InputDecoration(labelText: 'Medicamento'))),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: TextFormField(controller: i.dosis, decoration: const InputDecoration(labelText: 'Dosis'),
                          validator: (v) => i.medicamento.text.trim().isNotEmpty && (v ?? '').trim().isEmpty ? 'Obligatorio' : null)),
                      IconButton(onPressed: _ind.length == 1 ? null : () => setState(() => _ind.removeAt(n)), icon: const Icon(Icons.delete_outline)),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(flex: 3, child: TextFormField(controller: i.frecuencia, decoration: const InputDecoration(labelText: 'Frecuencia'),
                          validator: (v) => i.medicamento.text.trim().isNotEmpty && (v ?? '').trim().isEmpty ? 'Obligatorio' : null)),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: TextFormField(controller: i.duracion, keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Días'),
                          validator: (v) => (v ?? '').isEmpty || (int.tryParse(v!) ?? 0).clamp(1, 365) == int.tryParse(v) ? null : '1-365')),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: i.via,
                          decoration: const InputDecoration(labelText: 'Vía'),
                          items: [for (final v in ['ORAL', 'INTRAVENOSA', 'INTRAMUSCULAR', 'SUBCUTANEA', 'TOPICA', 'INHALATORIA', 'OTRA'])
                            DropdownMenuItem(value: v, child: Text(v))],
                          onChanged: (v) => i.via = v!,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    TextFormField(controller: i.notas, decoration: const InputDecoration(labelText: 'Indicaciones adicionales')),
                  ]),
                ),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _guardar, child: const Text('Registrar tratamiento')),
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

// ------------------------------------------------------------------ seguimiento
Future<Json?> dialogoSeguimiento(BuildContext context) {
  final nota = TextEditingController();
  final form = GlobalKey<FormState>();
  var evolucion = 'ESTABLE';
  return showDialog<Json>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Registrar seguimiento'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'MEJORA', label: Text('Mejora')),
                  ButtonSegment(value: 'ESTABLE', label: Text('Estable')),
                  ButtonSegment(value: 'EMPEORA', label: Text('Empeora')),
                  ButtonSegment(value: 'ALTA', label: Text('Alta')),
                ],
                selected: {evolucion},
                onSelectionChanged: (s) => set(() => evolucion = s.first),
              ),
              if (evolucion == 'ALTA')
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('El alta finaliza el tratamiento.')),
              const SizedBox(height: 12),
              TextFormField(
                controller: nota,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Nota de evolución'),
                validator: (v) => (v ?? '').trim().length < 3 ? 'Mínimo 3 caracteres' : null,
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => form.currentState!.validate()
                  ? Navigator.pop(ctx, <String, dynamic>{'nota': nota.text.trim(), 'evolucion': evolucion})
                  : null,
              child: const Text('Guardar')),
        ],
      ),
    ),
  );
}
