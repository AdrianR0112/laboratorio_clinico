import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/descarga.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import 'dialogos.dart';

/// Detalle de un resultado. Acciones según el rol:
///  - Paciente: descargar PDF.
///  - Laboratorista: validar/publicar (If-Match con el ETag), corregir.
///  - Médico: registrar observación y crear tratamiento.
class ResultadoDetallePage extends StatefulWidget {
  const ResultadoDetallePage({super.key, required this.id});
  final int id;

  @override
  State<ResultadoDetallePage> createState() => _ResultadoDetallePageState();
}

class _ResultadoDetallePageState extends State<ResultadoDetallePage> {
  late Future<Respuesta<Map>> _futuro = Api.i.getR<Map>('/api/resultados/${widget.id}');
  bool _ocupado = false;

  void _recargar() => setState(() => _futuro = Api.i.getR<Map>('/api/resultados/${widget.id}'));

  Future<void> _pdf(Json r) async {
    setState(() => _ocupado = true);
    await ejecutar(context, () async {
      final b = await Api.i.bytes('/api/resultados/${widget.id}/pdf');
      descargarArchivo(b, 'resultado_${r['solicitud_codigo']}_${widget.id}.pdf', 'application/pdf');
    });
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _validar(String? etag) async {
    if (!await confirmar(context, 'Validar y publicar', 'El paciente podrá ver el resultado y recibirá una notificación.',
        accion: 'Publicar')) {
      return;
    }
    if (!mounted) return;
    await ejecutar(context, () => Api.i.post('/api/resultados/${widget.id}/validar', ifMatch: etag),
        exito: 'Resultado validado y publicado');
    _recargar();
  }

  Future<void> _observar() async {
    final t = await dialogoTexto(context, 'Observación médica', 'Observación sobre el resultado', lineas: 4);
    if (t == null || !mounted) return;
    await ejecutar(context, () => Api.i.post('/api/resultados/${widget.id}/observaciones', cuerpo: {'observacion': t}),
        exito: 'Observación registrada');
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final rol = Sesion.instancia.rolPrincipal;
    return Estructura(
      titulo: 'Resultado de laboratorio',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Cargador<Respuesta<Map>>(
        future: _futuro,
        onReintentar: _recargar,
        builder: (c, resp) {
          final r = resp.datos.cast<String, dynamic>();
          final publicado = ['PUBLICADO', 'CORREGIDO'].contains(r['estado']);
          final obs = ((r['observaciones'] as List?) ?? const []).cast<Map>();
          final fuera = ((r['valores'] as List?) ?? const []).where((v) => (v as Map)['fuera_rango'] == true).length;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Seccion(
              titulo: '${r['examen']}',
              accion: EstadoChip(r['estado']),
              child: Column(children: [
                Dato('Paciente', '${r['paciente']} (${r['cedula']})'),
                Dato('Solicitud', '${r['solicitud_codigo']}'),
                Dato('Muestra', '${r['codigo_muestra'] ?? '—'} · ${fechaHora(r['fecha_toma_muestra'])}'),
                if (r['medico_solicitante'] != null) Dato('Médico solicitante', '${r['medico_solicitante']}'),
                Dato('Analizado por', '${r['laboratorista'] ?? '—'}'),
                if (r['validado_por'] != null) Dato('Validado por', '${r['validado_por']} · ${fechaHora(r['fecha_validacion'])}'),
                Dato('Versión', 'v${r['version'] ?? 1}'),
                if (resp.origen == 'supabase') const Dato('Origen', 'Réplica de contingencia (Supabase)'),
              ]),
            ),
            Seccion(
              titulo: fuera > 0 ? 'Valores ($fuera fuera de rango)' : 'Valores',
              child: TablaValores((r['valores'] as List?) ?? const []),
            ),
            if (r['conclusion'] != null) Seccion(titulo: 'Conclusión del laboratorio', child: Text('${r['conclusion']}')),
            Seccion(
              titulo: 'Observaciones del médico tratante',
              accion: rol == 'MEDICO' && publicado
                  ? TextButton.icon(onPressed: _observar, icon: const Icon(Icons.add_comment_outlined), label: const Text('Agregar'))
                  : null,
              child: obs.isEmpty
                  ? const Text('Sin observaciones.')
                  : Column(children: [
                      for (final o in obs)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.comment_outlined),
                          title: Text('${o['observacion']}'),
                          subtitle: Text('${o['medico']} · ${fechaHora(o['fecha'])}'),
                        ),
                    ]),
            ),
            Wrap(spacing: 12, runSpacing: 12, children: [
              if (publicado || rol != 'PACIENTE')
                FilledButton.icon(
                    onPressed: _ocupado ? null : () => _pdf(r),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Descargar PDF')),
              if (rol == 'LABORATORISTA' && r['estado'] == 'BORRADOR') ...[
                FilledButton.icon(
                    onPressed: () => _validar(resp.etag), icon: const Icon(Icons.verified), label: const Text('Validar y publicar')),
                OutlinedButton.icon(
                    onPressed: () => context.go('/laboratorista/resultado/${r['detalle_id']}?tipo=${r['tipo_examen_id']}&resultado=${widget.id}'),
                    icon: const Icon(Icons.edit),
                    label: const Text('Editar valores')),
              ],
              if (rol == 'LABORATORISTA' && publicado)
                OutlinedButton.icon(
                    onPressed: () => context.go(
                        '/laboratorista/resultado/${r['detalle_id']}?tipo=${r['tipo_examen_id']}&resultado=${widget.id}&correccion=1'),
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Corregir resultado')),
              if (rol == 'MEDICO' && publicado)
                OutlinedButton.icon(
                  onPressed: () async {
                    final t = await dialogoNuevoTratamiento(context,
                        pacienteId: r['paciente_id'] as int, solicitudId: r['solicitud_id'] as int?, pacienteNombre: '${r['paciente']}');
                    if (t != null && context.mounted) context.go('/tratamientos/${t['tratamiento_id']}');
                  },
                  icon: const Icon(Icons.medication),
                  label: const Text('Indicar tratamiento'),
                ),
            ]),
          ]);
        },
      ),
    );
  }
}
