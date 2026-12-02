import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import 'dialogos.dart';

class CitasPage extends StatefulWidget {
  const CitasPage({super.key});

  @override
  State<CitasPage> createState() => _CitasPageState();
}

class _CitasPageState extends State<CitasPage> {
  late Future<List<Json>> _futuro = Api.i.items('/api/citas');
  List<Json>? _citasActualizadas;
  Timer? _reloj;
  bool _actualizando = false;
  bool _errorActualizacionMostrado = false;
  bool _dialogoCancelacionAbierto = false;
  bool _actualizacionPendiente = false;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _actualizarAutomaticamente(),
    );
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  void _recargar() => setState(() {
    _citasActualizadas = null;
    _futuro = Api.i.items('/api/citas');
  });

  Future<void> _actualizarAutomaticamente() async {
    if (_actualizando || _dialogoCancelacionAbierto) {
      _actualizacionPendiente = true;
      return;
    }
    _actualizando = true;
    _actualizacionPendiente = false;
    try {
      final citas = await Api.i.items('/api/citas');
      if (!mounted || _dialogoCancelacionAbierto) {
        _actualizacionPendiente = true;
        return;
      }
      setState(() => _citasActualizadas = citas);
      _errorActualizacionMostrado = false;
    } on ApiException catch (e) {
      if (mounted && !_errorActualizacionMostrado) {
        mostrarError(context, e);
        _errorActualizacionMostrado = true;
      }
    } finally {
      _actualizando = false;
      if (mounted &&
          _actualizacionPendiente &&
          !_dialogoCancelacionAbierto) {
        _actualizacionPendiente = false;
        unawaited(_actualizarAutomaticamente());
      }
    }
  }

  /// Cancelación con control optimista: se obtiene el ETag vigente y se envía en If-Match.
  Future<void> _cancelar(Json c) async {
    _dialogoCancelacionAbierto = true;
    try {
      final motivo = await dialogoTexto(
        context,
        'Cancelar cita ${c['codigo']}',
        'Motivo de la cancelación',
      );
      if (motivo == null || !mounted) return;
      await ejecutar(context, () async {
        final r = await Api.i.getR<Map>('/api/citas/${c['cita_id']}');
        await Api.i.post(
          '/api/citas/${c['cita_id']}/cancelar',
          cuerpo: {'motivo': motivo},
          ifMatch: r.etag,
        );
      }, exito: 'Cita cancelada; el horario quedó libre.');
    } finally {
      _dialogoCancelacionAbierto = false;
      if (mounted) unawaited(_actualizarAutomaticamente());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Mis citas',
      fab: Sesion.instancia.puede('citas:crear')
          ? FloatingActionButton.extended(
              onPressed: () => context.go('/paciente/reservar'),
              icon: const Icon(Icons.add),
              label: const Text('Nueva cita'),
            )
          : null,
      child: Cargador<List<Json>>(
        future: _futuro,
        onReintentar: _recargar,
        esVacio: (l) => (_citasActualizadas ?? l).isEmpty,
        vacio: 'No tiene citas registradas.',
        builder: (c, citasIniciales) {
          final citas = _citasActualizadas ?? citasIniciales;
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: citas.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (c, i) {
              final x = citas[i];
              final activa = ['RESERVADA', 'CONFIRMADA'].contains(
                x['estado'],
              );
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.event, size: 32),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${fecha(x['fecha'])} · ${hora(x['hora_inicio'])} – ${hora(x['hora_fin'])}',
                                  style: Theme.of(c).textTheme.titleMedium,
                                ),
                                Text(
                                  '${x['codigo']}${x['motivo'] != null ? ' · ${x['motivo']}' : ''}',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          EstadoChip(x['estado'], texto: etiquetaCita(x['estado'])),
                          if (activa) ...[
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () async {
                                final s = await dialogoNuevaSolicitud(
                                  context,
                                  citaId: x['cita_id'] as int,
                                );
                                if (s != null && context.mounted) {
                                  context.go(
                                    '/paciente/solicitudes/${s['solicitud_id']}',
                                  );
                                }
                              },
                              child: const Text('Solicitar exámenes'),
                            ),
                            if (Sesion.instancia.puede('citas:cancelar'))
                              IconButton(
                                tooltip: 'Cancelar cita',
                                onPressed: () => _cancelar(x),
                                icon: const Icon(Icons.event_busy),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
