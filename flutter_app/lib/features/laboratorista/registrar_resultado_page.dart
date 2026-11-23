import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Formulario de resultados generado a partir de los parámetros del examen.
/// Marca en vivo los valores fuera del rango de referencia. Tras guardar (BORRADOR) permite
/// validar y publicar en el mismo paso usando el ETag devuelto (control optimista).
class RegistrarResultadoPage extends StatefulWidget {
  const RegistrarResultadoPage(
      {super.key, required this.detalleId, required this.tipoExamenId, this.resultadoId, this.correccion = false});
  final int detalleId, tipoExamenId;
  final int? resultadoId;
  final bool correccion;

  @override
  State<RegistrarResultadoPage> createState() => _RegistrarResultadoPageState();
}

class _RegistrarResultadoPageState extends State<RegistrarResultadoPage> {
  final _form = GlobalKey<FormState>();
  final _ctrl = <int, TextEditingController>{};
  final _conclusion = TextEditingController();
  late final Future<Json> _futuro = _cargar();
  bool _enviando = false;

  Future<Json> _cargar() async {
    final ex = (await Api.i.get<Map>('/api/publico/examenes/${widget.tipoExamenId}')).cast<String, dynamic>();
    for (final p in (ex['parametros'] as List).cast<Map>()) {
      _ctrl[p['id'] as int] = TextEditingController();
    }
    if (widget.resultadoId != null) {
      final r = await Api.i.get<Map>('/api/resultados/${widget.resultadoId}');
      _conclusion.text = '${r['conclusion'] ?? ''}';
      for (final v in (r['valores'] as List).cast<Map>()) {
        _ctrl[v['parametro_id']]?.text = v['valor_numerico'] != null ? num4(v['valor_numerico']) : '${v['valor_texto'] ?? ''}';
      }
    }
    return ex;
  }

  bool _numerico(Map p) => p['valor_min'] != null || p['valor_max'] != null;

  bool _fuera(Map p) {
    final v = _ctrl[p['id']]!.text.trim();
    if (v.isEmpty) return false;
    if (_numerico(p)) {
      final n = double.tryParse(v.replaceAll(',', '.'));
      if (n == null) return false;
      return (p['valor_min'] != null && n < (p['valor_min'] as num)) || (p['valor_max'] != null && n > (p['valor_max'] as num));
    }
    final ref = '${p['referencia_texto']}';
    return ref != 'Informativo' && v.toLowerCase() != ref.toLowerCase();
  }

  Future<void> _guardar(List<Map> params, {required bool publicar}) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final valores = [
      for (final p in params)
        if (_ctrl[p['id']]!.text.trim().isNotEmpty)
          _numerico(p)
              ? {'parametro_id': p['id'], 'valor_numerico': double.parse(_ctrl[p['id']]!.text.trim().replaceAll(',', '.'))}
              : {'parametro_id': p['id'], 'valor_texto': _ctrl[p['id']]!.text.trim()}
    ];
    int? id;
    final ok = await ejecutar(context, () async {
      final r = await Api.i.postR<Map>('/api/resultados', cuerpo: {
        'detalle_id': widget.detalleId,
        'valores': valores,
        if (_conclusion.text.trim().isNotEmpty) 'conclusion': _conclusion.text.trim(),
        'es_correccion': widget.correccion,
      });
      id = r.datos['resultado_id'] as int;
      if (publicar) await Api.i.post('/api/resultados/$id/validar', ifMatch: r.etag);
    }, exito: publicar ? 'Resultado validado y publicado' : 'Resultado guardado como borrador');
    if (!mounted) return;
    setState(() => _enviando = false);
    if (ok && id != null) context.go('/resultados/$id');
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: widget.correccion ? 'Corregir resultado' : 'Registrar resultado',
      child: Cargador<Json>(
        future: _futuro,
        builder: (c, ex) {
          final params = (ex['parametros'] as List).cast<Map>();
          return Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (widget.correccion)
                Card(
                  color: Colors.amber.shade50,
                  child: const ListTile(
                    leading: Icon(Icons.history),
                    title: Text('Corrección de un resultado publicado'),
                    subtitle: Text('Se creará una nueva versión que deberá validarse nuevamente. El paciente verá el resultado como CORREGIDO.'),
                  ),
                ),
              Seccion(
                titulo: '${ex['nombre']}',
                child: Column(children: [
                  for (final p in params)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: StatefulBuilder(builder: (c2, set) {
                        final fuera = _fuera(p);
                        return TextFormField(
                          controller: _ctrl[p['id']],
                          keyboardType: _numerico(p) ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
                          onChanged: (_) => set(() {}),
                          decoration: InputDecoration(
                            labelText: '${p['nombre']}${p['unidad'] != null ? ' (${p['unidad']})' : ''}',
                            helperText: _numerico(p)
                                ? 'Referencia: ${num4(p['valor_min'])} – ${num4(p['valor_max'])}'
                                : 'Referencia: ${p['referencia_texto']}',
                            suffixIcon: fuera ? Icon(Icons.warning_amber_rounded, color: Theme.of(c2).colorScheme.error) : null,
                            helperStyle: fuera ? TextStyle(color: Theme.of(c2).colorScheme.error) : null,
                          ),
                          validator: (v) {
                            final t = (v ?? '').trim();
                            if (t.isEmpty) return 'Ingrese el valor';
                            if (_numerico(p) && double.tryParse(t.replaceAll(',', '.')) == null) return 'Debe ser numérico';
                            return null;
                          },
                        );
                      }),
                    ),
                  TextFormField(controller: _conclusion, maxLines: 3, maxLength: 1000,
                      decoration: const InputDecoration(labelText: 'Conclusión / comentario del laboratorio')),
                ]),
              ),
              Wrap(spacing: 12, children: [
                OutlinedButton.icon(
                    onPressed: _enviando ? null : () => _guardar(params, publicar: false),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Guardar borrador')),
                FilledButton.icon(
                    onPressed: _enviando ? null : () => _guardar(params, publicar: true),
                    icon: const Icon(Icons.verified),
                    label: const Text('Guardar, validar y publicar')),
              ]),
            ]),
          );
        },
      ),
    );
  }
}
