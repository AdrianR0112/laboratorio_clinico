import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/descarga.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';

/// Detalle de un resultado del paciente (la API solo devuelve los propios y publicados).
/// La descarga del PDF exige el permiso `resultados:descargar_pdf`.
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

  @override
  Widget build(BuildContext context) {
    final pdf = Sesion.instancia.puede('resultados:descargar_pdf');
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
              child: obs.isEmpty
                  ? const Text('Sin observaciones.')
                  : Column(children: [
                      for (final o in obs)
                        FichaClinica(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.comment_outlined),
                          title: Text('${o['observacion']}'),
                          subtitle: Text('${o['medico']} · ${fechaHora(o['fecha'])}'),
                        ),
                    ]),
            ),
            if (publicado && pdf)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                    onPressed: _ocupado ? null : () => _pdf(r),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Descargar PDF')),
              ),
          ]);
        },
      ),
    );
  }
}
