import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../comun/dialogos.dart';

/// Reserva de cita. Si otro paciente toma el último cupo al mismo tiempo, la API responde 409
/// (control de concurrencia en la base de datos) y se recargan los horarios.
class ReservarPage extends StatefulWidget {
  const ReservarPage({super.key, this.pacienteId, this.pacienteNombre});
  final int? pacienteId; // reserva en ventanilla (laboratorista)
  final String? pacienteNombre;

  @override
  State<ReservarPage> createState() => _ReservarPageState();
}

class _ReservarPageState extends State<ReservarPage> {
  late Future<List<Json>> _futuro = _cargar();
  String? _dia;
  Json? _franja;
  final _motivo = TextEditingController();
  bool _enviando = false;

  Future<List<Json>> _cargar() async {
    final d = await Api.i.get<Map>('/api/citas/franjas');
    return ((d['franjas'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  void _recargar() => setState(() {
        _franja = null;
        _futuro = _cargar();
      });

  Future<void> _reservar() async {
    final f = _franja!;
    setState(() => _enviando = true);
    try {
      final cita = await Api.i.post<Map>('/api/citas', cuerpo: {
        'franja_id': f['franja_id'],
        if (_motivo.text.trim().isNotEmpty) 'motivo': _motivo.text.trim(),
        'paciente_id': ?widget.pacienteId,
      });
      if (!mounted) return;
      final pedir = await confirmar(context, 'Cita reservada ${cita['codigo']}',
          'Su cita es el ${fecha(cita['fecha'])} a las ${hora(cita['hora_inicio'])}. '
          'Recibirá la confirmación por correo.\n\n¿Desea elegir ahora los exámenes a realizarse?',
          accion: 'Elegir exámenes');
      if (!mounted) return;
      if (pedir) {
        final s = await dialogoNuevaSolicitud(context, citaId: cita['cita_id'] as int, pacienteId: widget.pacienteId,
            pacienteNombre: widget.pacienteNombre);
        if (!mounted) return;
        if (s != null) {
          context.go(widget.pacienteId == null ? '/paciente/solicitudes/${s['solicitud_id']}' : '/solicitudes/${s['solicitud_id']}');
          return;
        }
      }
      if (widget.pacienteId == null) {
        context.go('/paciente/citas');
      } else {
        Navigator.of(context).maybePop();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.codigo == 50010) {
        mostrarMensaje(context, 'Ese horario acaba de ocuparse por otro paciente. Elija otro horario.', error: true);
        _recargar();
      } else {
        mostrarError(context, e);
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cuerpo = Cargador<List<Json>>(
      future: _futuro,
      onReintentar: _recargar,
      esVacio: (l) => l.isEmpty,
      vacio: 'No hay horarios disponibles en los próximos días.',
      builder: (c, franjas) {
        final dias = <String, List<Json>>{};
        for (final f in franjas) {
          (dias[f['fecha'] as String] ??= []).add(f);
        }
        _dia = dias.containsKey(_dia) ? _dia : dias.keys.first;
        final tema = Theme.of(c);
        return ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.pacienteNombre != null)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Paciente: ${widget.pacienteNombre}', style: tema.textTheme.titleMedium)),
          Text('1. Elija el día', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          SizedBox(
            height: 74,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final d in dias.keys)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: d == _dia,
                    onSelected: (_) => setState(() {
                      _dia = d;
                      _franja = null;
                    }),
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(DateFormat('EEE', 'es').format(DateTime.parse(d)).toUpperCase()),
                        Text(DateFormat('d MMM', 'es').format(DateTime.parse(d)), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 20),
          Text('2. Elija la hora', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in dias[_dia]!)
              ChoiceChip(
                selected: _franja?['franja_id'] == f['franja_id'],
                onSelected: (_) => setState(() => _franja = f),
                avatar: const Icon(Icons.schedule, size: 16),
                label: Text('${hora(f['hora_inicio'])}  (${f['cupos_libres']} cupo${f['cupos_libres'] == 1 ? '' : 's'})'),
              ),
          ]),
          const SizedBox(height: 20),
          Text('3. Motivo (opcional)', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(controller: _motivo, maxLength: 300, decoration: const InputDecoration(hintText: 'Ej: control anual')),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _franja == null || _enviando ? null : _reservar,
            icon: _enviando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check),
            label: Text(_franja == null
                ? 'Seleccione un horario'
                : 'Reservar ${fecha(_franja!['fecha'])} a las ${hora(_franja!['hora_inicio'])}'),
          ),
        ]);
      },
    );

    if (widget.pacienteId != null) {
      return Scaffold(appBar: AppBar(title: const Text('Reservar cita en ventanilla')), body: cuerpo);
    }
    return Estructura(
      titulo: 'Reservar cita',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh), tooltip: 'Actualizar horarios')],
      child: cuerpo,
    );
  }
}
