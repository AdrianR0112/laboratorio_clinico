import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';

/// Reserva de cita. Si otro paciente toma el último cupo al mismo tiempo, la API responde 409
/// (control de concurrencia en la base de datos) y se recargan los horarios.
class ReservarPage extends StatefulWidget {
  const ReservarPage({super.key});

  @override
  State<ReservarPage> createState() => _ReservarPageState();
}

class _ReservarPageState extends State<ReservarPage> {
  late Future<List<Json>> _futuro = Future.value([]);
  late Future<List<Json>> _medicosFuturo = Api.i.lista('/api/citas/medicos');
  Json? _medico;
  String _buscarMedico = '';
  List<Json>? _franjasActualizadas;
  final _form = GlobalKey<FormState>();
  String? _dia;
  Json? _franja;
  DateTime? _desde;
  DateTime? _hasta;
  final _motivo = TextEditingController();
  bool _enviando = false;
  bool _actualizando = false;
  bool _errorActualizacionMostrado = false;
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      _actualizarDisponibilidad();
      setState(() {
        if (_franja != null &&
            !_inicioFranja(_franja!).isAfter(DateTime.now())) {
          _franja = null;
        }
      });
    });
  }

  DateTime _inicioFranja(Json franja) {
    return DateTime.parse(
      '${franja['fecha']}T${hora(franja['hora_inicio'])}:00-05:00',
    );
  }

  String _claveFranja(Json franja) {
    final fechaFranja = DateTime.parse(franja['fecha'].toString());
    return '${DateFormat('yyyy-MM-dd').format(fechaFranja)} ${hora(franja['hora_inicio'])}';
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _motivo.dispose();
    super.dispose();
  }

  List<Json> _franjasFuturas(List<Json> franjas) {
    final ahora = DateTime.now();
    return franjas.where((f) => _inicioFranja(f).isAfter(ahora)).toList();
  }

  Future<List<Json>> _cargar() async {
    final mid = _medico?['medico_id'];
    if (mid == null) return [];
    final d = await Api.i.get<Map>(
      '/api/citas/franjas',
      query: {'medico_id': mid},
    );
    final franjas = ((d['franjas'] as List?) ?? const [])
        .cast<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
    final citas = await Api.i.items('/api/citas', query: {'size': 100});
    if (!mounted || mid != _medico?['medico_id']) return [];
    _desde = DateUtils.dateOnly(DateTime.parse(d['desde'].toString()));
    _hasta = DateUtils.dateOnly(DateTime.parse(d['hasta'].toString()));
    final diasReservados = citas
        .where((c) => ['RESERVADA', 'CONFIRMADA'].contains(c['estado']))
        .map((c) => c['fecha'].toString())
        .toSet();
    final franjasReservadas = <int>{};
    final clavesReservadas = <String>{};
    for (final cita in citas) {
      if (cita['estado'] == 'CANCELADA') continue;
      final franjaId = cita['franja_id'];
      if (franjaId is int) {
        franjasReservadas.add(franjaId);
      } else {
        clavesReservadas.add(_claveFranja(cita));
      }
    }
    return franjas
        .where(
          (franja) =>
              !diasReservados.contains(franja['fecha'].toString()) &&
              !franjasReservadas.contains(franja['franja_id']) &&
              !clavesReservadas.contains(_claveFranja(franja)),
        )
        .toList();
  }

  Future<void> _actualizarDisponibilidad() async {
    if (_actualizando || _medico == null || _enviando) return;
    final mid = _medico!['medico_id'];
    _actualizando = true;
    try {
      final franjas = await _cargar();
      if (!mounted || mid != _medico?['medico_id']) return;
      setState(() {
        _franjasActualizadas = franjas;
        if (_franja != null &&
            !franjas.any((f) => f['franja_id'] == _franja!['franja_id'])) {
          _franja = null;
        }
      });
      _errorActualizacionMostrado = false;
    } on ApiException catch (e) {
      if (mounted &&
          mid == _medico?['medico_id'] &&
          !_errorActualizacionMostrado) {
        mostrarError(context, e);
        _errorActualizacionMostrado = true;
      }
    } finally {
      _actualizando = false;
    }
  }

  void _recargar() => setState(() {
    _franja = null;
    _franjasActualizadas = null;
    _futuro = _cargar();
  });

  Future<void> _reservar() async {
    if (_enviando ||
        _medico == null ||
        _franja == null ||
        _form.currentState?.validate() != true) {
      return;
    }
    final f = _franja!;
    final medico = _medico!;
    if (!_inicioFranja(f).isAfter(DateTime.now())) {
      mostrarMensaje(
        context,
        'Ese horario ya pasó. Elija una hora disponible.',
        error: true,
      );
      _recargar();
      return;
    }
    final confirmado = await confirmar(
      context,
      'Confirmar reserva',
      '¿Desea reservar una consulta gratuita con ${medico['medico']} para el ${fecha(f['fecha'])} a las ${hora(f['hora_inicio'])}?',
      accion: 'Reservar cita',
    );
    if (!confirmado || !mounted) return;
    setState(() => _enviando = true);
    try {
      final cita = await Api.i.post<Map>(
        '/api/citas',
        cuerpo: {
          'franja_id': f['franja_id'],
          'medico_id': medico['medico_id'],
          if (_motivo.text.trim().isNotEmpty) 'motivo': _motivo.text.trim(),
        },
      );
      if (!mounted) return;
      mostrarMensaje(
        context,
        'Consulta gratuita ${cita['codigo']} reservada con ${medico['medico']}.',
      );
      context.go('/paciente/citas');
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.codigo == 50010) {
        mostrarMensaje(
          context,
          'Ese horario acaba de ocuparse por otro paciente. Elija otro horario.',
          error: true,
        );
        _recargar();
      } else if (e.codigo == 50012) {
        mostrarMensaje(
          context,
          'Esta cuenta ya tiene una cita activa ese día o una reserva en ese horario. Se actualizará la disponibilidad.',
          error: true,
        );
        _recargar();
      } else if (e.codigo == 50013) {
        mostrarMensaje(
          context,
          'Ese horario ya pasó. Elija una hora disponible.',
          error: true,
        );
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
      esVacio: (l) => _franjasFuturas(_franjasActualizadas ?? l).isEmpty,
      vacio: 'No hay horarios disponibles en los próximos días.',
      builder: (c, franjas) {
        final dias = <String, List<Json>>{};
        for (final f in _franjasFuturas(_franjasActualizadas ?? franjas)) {
          (dias[f['fecha'] as String] ??= []).add(f);
        }
        _dia = dias.containsKey(_dia) ? _dia : dias.keys.first;
        final tema = Theme.of(c);
        final fechaSeleccionada = DateTime.parse(_dia!);
        final horarios = dias[_dia]!;
        final manana = horarios
            .where(
              (f) => int.parse(hora(f['hora_inicio']).split(':').first) < 12,
            )
            .toList();
        final tarde = horarios
            .where(
              (f) => int.parse(hora(f['hora_inicio']).split(':').first) >= 12,
            )
            .toList();

        Widget grupoHorarios(String titulo, List<Json> franjasDelDia) {
          if (franjasDelDia.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: tema.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final f in franjasDelDia)
                    ChoiceChip(
                      selected: _franja?['franja_id'] == f['franja_id'],
                      onSelected: (_) {
                        if (!_inicioFranja(f).isAfter(DateTime.now())) {
                          setState(() => _franja = null);
                          return;
                        }
                        setState(() => _franja = f);
                      },
                      avatar: const Icon(Icons.schedule, size: 18),
                      label: Text(
                        '${hora(f['hora_inicio'])}  ·  ${f['cupos_libres']} '
                        'cupo${f['cupos_libres'] == 1 ? '' : 's'}',
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                ],
              ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('2. Elija el día', style: tema.textTheme.titleLarge),
            const SizedBox(height: 12),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  color: tema.colorScheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        CalendarDatePicker(
                          initialDate: fechaSeleccionada,
                          firstDate: _desde!,
                          lastDate: _hasta!,
                          currentDate: DateUtils.dateOnly(DateTime.now()),
                          selectableDayPredicate: (dia) => dias.containsKey(
                            DateFormat('yyyy-MM-dd').format(dia),
                          ),
                          onDateChanged: (dia) => setState(() {
                            _dia = DateFormat('yyyy-MM-dd').format(dia);
                            _franja = null;
                          }),
                        ),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 12,
                              color: tema.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            const Text('Día con horarios'),
                            const SizedBox(width: 18),
                            Icon(
                              Icons.circle,
                              size: 12,
                              color: tema.colorScheme.onSurface.withValues(
                                alpha: 0.25,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text('No disponible'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              '3. Horarios del ${DateFormat('EEEE d MMMM', 'es').format(fechaSeleccionada)}',
              style: tema.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    grupoHorarios('Mañana', manana),
                    if (manana.isNotEmpty && tarde.isNotEmpty)
                      const SizedBox(height: 20),
                    grupoHorarios('Tarde', tarde),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              '4. Motivo de consulta (opcional)',
              style: tema.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Form(
              key: _form,
              child: TextFormField(
                controller: _motivo,
                inputFormatters: [sinEmojisInputFormatter],
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Motivo (opcional)',
                  hintText: 'Ej: control anual',
                ),
                validator: (v) => validarTextoOpcional(v, maximo: 300),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _franja == null || _enviando ? null : _reservar,
              icon: _enviando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(
                _franja == null
                    ? 'Seleccione un horario'
                    : 'Reservar ${fecha(_franja!['fecha'])} a las ${hora(_franja!['hora_inicio'])}',
              ),
            ),
          ],
        );
      },
    );

    return Estructura(
      titulo: 'Reservar consulta médica',
      child: Cargador<List<Json>>(
        future: _medicosFuturo,
        onReintentar: () => setState(() {
          _medicosFuturo = Api.i.lista('/api/citas/medicos');
        }),
        esVacio: (m) => m.isEmpty,
        vacio: 'No hay médicos disponibles para reservar consultas.',
        builder: (context, medicos) {
          final query = _buscarMedico.trim().toLowerCase();
          final coincidencias = medicos
              .where(
                (m) => '${m['medico']} ${m['especialidad']}'
                    .toLowerCase()
                    .contains(query),
              )
              .toList();
          final medicosFiltrados = [...coincidencias];
          if (_medico != null &&
              !coincidencias.any(
                (m) => m['medico_id'] == _medico!['medico_id'],
              )) {
            medicosFiltrados.insert(0, _medico!);
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'La consulta médica es gratuita. Los exámenes se solicitan y pagan por separado.',
                    ),
                    const SizedBox(height: 12),
                    CampoBusqueda(
                      valor: _buscarMedico,
                      hintText: 'Buscar médico o especialidad',
                      onChanged: (v) => setState(() => _buscarMedico = v),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _medico?['medico_id'] as int?,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Médico tratante',
                      ),
                      items: [
                        for (final m in medicosFiltrados)
                          DropdownMenuItem<int>(
                            value: m['medico_id'] as int,
                            child: Text(
                              '${m['medico']} · ${m['especialidad'] ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _enviando || coincidencias.isEmpty
                          ? null
                          : (id) {
                              if (id == _medico?['medico_id']) return;
                              setState(() {
                                _medico = medicos.firstWhere(
                                  (m) => m['medico_id'] == id,
                                );
                                _dia = null;
                                _franja = null;
                                _franjasActualizadas = null;
                                _futuro = _cargar();
                              });
                            },
                    ),
                    if (coincidencias.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'No hay médicos que coincidan con la búsqueda.',
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _medico == null
                    ? const Center(
                        child: Text(
                          'Seleccione un médico para consultar sus horarios.',
                        ),
                      )
                    : cuerpo,
              ),
            ],
          );
        },
      ),
    );
  }
}
