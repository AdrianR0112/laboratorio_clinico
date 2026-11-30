import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

class TratamientoDetallePage extends StatefulWidget {
  const TratamientoDetallePage({super.key, required this.id});
  final int id;

  @override
  State<TratamientoDetallePage> createState() => _TratamientoDetallePageState();
}

class _TratamientoDetallePageState extends State<TratamientoDetallePage> {
  late final Future<Json> _futuro = _cargar();
  Future<Json> _cargar() async => (await Api.i.get<Map>('/api/tratamientos/${widget.id}')).cast<String, dynamic>();

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Tratamiento',
      child: Cargador<Json>(
        future: _futuro,
        builder: (c, t) => ListView(padding: const EdgeInsets.all(16), children: [
          Seccion(
            titulo: '${t['diagnostico']}',
            accion: EstadoChip(t['estado']),
            child: Column(children: [
              Dato('Paciente', '${t['paciente']} (${t['cedula']})'),
              Dato('Médico', 'Dr(a). ${t['medico']} · ${t['especialidad']}'),
              if (t['cie10'] != null) Dato('CIE-10', '${t['cie10']}'),
              Dato('Periodo', '${fecha(t['fecha_inicio'])} – ${t['fecha_fin'] == null ? 'en curso' : fecha(t['fecha_fin'])}'),
              if (t['descripcion'] != null) Dato('Plan', '${t['descripcion']}'),
            ]),
          ),
          Seccion(
            titulo: 'Indicaciones',
            child: (t['indicaciones'] as List).isEmpty
                ? const Text('Sin medicación indicada.')
                : Column(children: [
                    for (final i in (t['indicaciones'] as List).cast<Map>())
                      FichaClinica(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.medication_liquid_outlined),
                        title: Text('${i['medicamento']} · ${i['dosis']}'),
                        subtitle: Text('${i['frecuencia']} · vía ${i['via']}'
                            '${i['duracion_dias'] != null ? ' · ${i['duracion_dias']} días' : ''}'
                            '${i['indicaciones'] != null ? '\n${i['indicaciones']}' : ''}'),
                      ),
                  ]),
          ),
          Seccion(
            titulo: 'Seguimiento',
            child: (t['seguimientos'] as List).isEmpty
                ? const Text('Sin controles registrados.')
                : Column(children: [
                    for (final s in (t['seguimientos'] as List).cast<Map>())
                      FichaClinica(
                        contentPadding: EdgeInsets.zero,
                        leading: EstadoChip(s['evolucion']),
                        title: Text('${s['nota']}'),
                        subtitle: Text('${s['medico']} · ${fechaHora(s['fecha'])}'),
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }
}
