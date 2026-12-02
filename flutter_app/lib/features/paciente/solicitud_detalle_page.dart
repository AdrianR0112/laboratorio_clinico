import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';
import 'dialogos.dart';

/// Medios de pago disponibles para el paciente (el efectivo solo se registra en ventanilla).
const _metodos = {
  'PAYPAL_SANDBOX': (
    'PayPal',
    'Pague con su cuenta PayPal (entorno sandbox de pruebas).',
    Icons.account_balance_wallet_outlined,
  ),
  'TRANSFERENCIA': (
    'Transferencia bancaria',
    'Transfiera a la cuenta del laboratorio y reporte su comprobante.',
    Icons.account_balance_outlined,
  ),
  'QR': (
    'Código QR',
    'Escanee el código con la app de su banco y reporte el comprobante.',
    Icons.qr_code_2,
  ),
};

const _nombresMetodo = {
  'PAYPAL_SANDBOX': 'PayPal',
  'TRANSFERENCIA': 'Transferencia',
  'QR': 'Código QR',
  'EFECTIVO': 'Efectivo (ventanilla)',
};

const _etiquetas = {
  'banco': 'Banco',
  'cuenta': 'N.º de cuenta',
  'tipo': 'Tipo de cuenta',
  'titular': 'Titular',
  'identificacion': 'RUC / identificación',
  'monto': 'Monto',
  'referencia': 'Referencia (incluir en la transferencia)',
};

/// Detalle de una solicitud del paciente: exámenes, resultados y pagos. Pagar exige el permiso `pagos:crear`.
///
/// PayPal: la API crea la orden y el paciente la aprueba en sandbox.paypal.com; PayPal lo devuelve a esta pantalla
/// con `?pago=aprobado|rechazado|cancelado|pendiente` (la captura la hace la API).
/// Transferencia/QR: el paciente reporta su comprobante y el laboratorio lo verifica.
class SolicitudDetallePage extends StatefulWidget {
  const SolicitudDetallePage({super.key, required this.id, this.resultadoPago});
  final int id;
  final String? resultadoPago;

  @override
  State<SolicitudDetallePage> createState() => _SolicitudDetallePageState();
}

class _SolicitudDetallePageState extends State<SolicitudDetallePage> {
  late Future<Json> _futuro = _cargar();
  String _metodo = 'PAYPAL_SANDBOX';
  String? _clave; // Idempotency-Key del intento actual (se reutiliza si el usuario reintenta el envío)
  bool _enviando = false;
  bool _cambiarMetodo = false;
  List<Json> _metodosDisponibles = [];
  Uint8List? _qr;
  int? _qrPago;
  final _comprobante = TextEditingController();
  final _banco = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final r = widget.resultadoPago;
    if (r != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _avisoRetorno(r));
    }
  }

  void _avisoRetorno(String r) {
    if (!mounted) return;
    switch (r) {
      case 'aprobado':
        mostrarMensaje(
          context,
          'Pago aprobado en PayPal. Le enviamos la confirmación por correo.',
        );
      case 'rechazado':
        mostrarMensaje(
          context,
          'PayPal no aprobó el pago. Puede intentar de nuevo o elegir otro medio.',
          error: true,
        );
      case 'cancelado':
        mostrarMensaje(
          context,
          'Canceló el pago en PayPal. Puede intentarlo de nuevo cuando quiera.',
          error: true,
        );
      default:
        mostrarMensaje(
          context,
          'Estamos confirmando su pago con PayPal. Use "Verificar pago" en unos segundos.',
        );
    }
  }

  /// Solicitud + detalle del intento de pago abierto (instrucciones, URL de PayPal, eventos).
  Future<Json> _cargar() async {
    final sol = (await Api.i.get<Map>('/api/solicitudes/${widget.id}'))
        .cast<String, dynamic>();
    if (sol['estado'] == 'PENDIENTE_PAGO' &&
        Sesion.instancia.puede('pagos:crear')) {
      _metodosDisponibles = await Api.i.lista('/api/pagos/metodos');
      if (_metodosDisponibles.isNotEmpty &&
          !_metodosDisponibles.any((m) => m['codigo'] == _metodo)) {
        _metodo = _metodosDisponibles.first['codigo'] as String;
      }
    } else {
      _metodosDisponibles = [];
    }
    final abierto = (sol['pagos'] as List).cast<Map>().lastWhere(
      (p) => ['PENDIENTE', 'PROCESANDO'].contains(p['estado']),
      orElse: () => const {},
    );
    if (abierto.isNotEmpty && sol['estado'] == 'PENDIENTE_PAGO') {
      sol['_abierto'] = (await Api.i.get<Map>(
        '/api/pagos/${abierto['pago_id']}',
      )).cast<String, dynamic>();
      if (abierto['metodo'] == 'QR' && _qrPago != abierto['pago_id']) {
        _qr = await Api.i.bytes('/api/pagos/${abierto['pago_id']}/qr');
        _qrPago = abierto['pago_id'] as int;
      }
    }
    return sol;
  }

  void _recargar() => setState(() => _futuro = _cargar());

  Future<void> _editar(Json sol) async {
    final actualizada = await dialogoEditarSolicitud(context, sol);
    if (actualizada == null || !mounted) return;
    _qr = null;
    _qrPago = null;
    setState(() => _futuro = Future.value(actualizada));
  }

  Future<void> _eliminar() async {
    final confirmarEliminacion = await confirmar(
      context,
      'Eliminar solicitud',
      'Se eliminará esta solicitud de la lista y no podrá pagarla. ¿Desea continuar?',
      accion: 'Eliminar solicitud',
    );
    if (!confirmarEliminacion || !mounted) return;

    setState(() => _enviando = true);
    final ok = await ejecutar(
      context,
      () => Api.i.post<Map>(
        '/api/solicitudes/${widget.id}/anular',
        cuerpo: {'motivo': 'Eliminada por el paciente.'},
      ),
      exito: 'Solicitud eliminada',
    );
    if (!mounted) return;
    setState(() => _enviando = false);
    if (ok) context.go('/paciente/solicitudes');
  }

  Future<void> _iniciarPago() async {
    if (!_metodosDisponibles.any((m) => m['codigo'] == _metodo)) {
      mostrarMensaje(
        context,
        'Ese medio de pago no está disponible.',
        error: true,
      );
      return;
    }
    setState(() => _enviando = true);
    _clave ??= Api.i.nuevaClaveIdempotencia();
    String? url;
    final ok = await ejecutar(context, () async {
      final r = await Api.i.post<Map>(
        '/api/pagos',
        cuerpo: {'solicitud_id': widget.id, 'metodo': _metodo},
        idempotencia: _clave,
      );
      url = (r['checkout'] as Map?)?['url'] as String?;
    });
    _clave = null;
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _cambiarMetodo = false;
    });
    if (ok && _metodo == 'PAYPAL_SANDBOX' && url != null) {
      await _irAPaypal(url!);
      return;
    }
    _recargar();
  }

  /// Abre PayPal en la misma pestaña; al terminar, PayPal vuelve a la API y esta redirige aquí.
  Future<void> _irAPaypal(String url) async {
    final abierto = await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
    if (!abierto && mounted) {
      mostrarMensaje(
        context,
        'No se pudo abrir PayPal. Intente nuevamente.',
        error: true,
      );
    }
  }

  Future<void> _verificar(int pagoId) async {
    setState(() => _enviando = true);
    await ejecutar(context, () async {
      final p = await Api.i.get<Map>('/api/pagos/$pagoId/estado');
      if (!mounted) return;
      switch (p['estado']) {
        case 'APROBADO':
          mostrarMensaje(
            context,
            'Pago aprobado. Le enviamos la confirmación por correo.',
          );
        case 'RECHAZADO' || 'EXPIRADO':
          mostrarMensaje(
            context,
            'Pago ${p['estado']}: ${p['motivo_rechazo'] ?? ''}',
            error: true,
          );
        default:
          mostrarMensaje(
            context,
            'PayPal aún no registra su aprobación. Complete el pago en PayPal.',
          );
      }
    });
    if (mounted) setState(() => _enviando = false);
    _recargar();
  }

  Future<void> _reportar(int pagoId) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final ok = await ejecutar(
      context,
      () => Api.i.post(
        '/api/pagos/$pagoId/comprobante',
        cuerpo: {
          'numero': _comprobante.text.trim(),
          if (_banco.text.trim().isNotEmpty) 'banco_origen': _banco.text.trim(),
          'fecha': isoFecha(DateTime.now()),
        },
      ),
      exito: 'Comprobante enviado. El laboratorio verificará su pago.',
    );
    if (!mounted) return;
    setState(() => _enviando = false);
    if (ok) {
      _comprobante.clear();
      _banco.clear();
      _recargar();
    }
  }

  @override
  void dispose() {
    _comprobante.dispose();
    _banco.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final puedePagar = s.puede('pagos:crear');
    final verResultados = s.puede('resultados:ver_propios');
    return Estructura(
      titulo: 'Solicitud de exámenes',
      child: Cargador<Json>(
        future: _futuro,
        onReintentar: _recargar,
        builder: (c, sol) {
          final pagos = (sol['pagos'] as List).cast<Map>();
          final pendiente = sol['estado'] == 'PENDIENTE_PAGO';
          final pagoAbierto = pagos.any(
            (p) => ['PENDIENTE', 'PROCESANDO'].contains(p['estado']),
          );
          final puedeModificar = pendiente && !pagoAbierto;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Seccion(
                titulo: '${sol['codigo']}',
                accion: EstadoChip(sol['estado']),
                child: Column(
                  children: [
                    Dato('Paciente', '${sol['paciente']} (${sol['cedula']})'),
                    if (sol['medico_solicitante'] != null &&
                        '${sol['medico_solicitante']}'.trim().isNotEmpty)
                      Dato(
                        'Médico solicitante',
                        '${sol['medico_solicitante']}',
                      ),
                    Dato('Prioridad', '${sol['prioridad']}'),
                    Dato('Creada', fechaHora(sol['created_at'])),
                    Dato('Total', dinero(sol['total'])),
                    if (sol['observaciones'] != null &&
                        '${sol['observaciones']}'.trim().isNotEmpty)
                      Dato('Observaciones', '${sol['observaciones']}'),
                  ],
                ),
              ),
              Seccion(
                titulo: 'Exámenes',
                accion: puedeModificar
                    ? Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _enviando ? null : () => _editar(sol),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Modificar'),
                          ),
                          TextButton.icon(
                            onPressed: _enviando ? null : _eliminar,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Eliminar'),
                          ),
                        ],
                      )
                    : null,
                child: Column(
                  children: [
                    for (final e in (sol['examenes'] as List).cast<Map>())
                      FichaClinica(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.science_outlined),
                        title: Text('${e['nombre']}'),
                        subtitle: Text(
                          '${dinero(e['precio_unitario'])}${e['codigo_muestra'] != null ? ' · Muestra ${e['codigo_muestra']}' : ''}',
                        ),
                        trailing: e['resultado_id'] != null && verResultados
                            ? FilledButton.tonal(
                                onPressed: () => context.go(
                                  '/resultados/${e['resultado_id']}',
                                ),
                                child: const Text('Ver resultado'),
                              )
                            : EstadoChip(e['estado']),
                      ),
                    if (pendiente && pagoAbierto)
                      const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'No se puede modificar mientras haya un pago pendiente de confirmación.',
                            ),
                      ),
                    if (!pendiente && sol['estado'] != 'ANULADA')
                      const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Solicitud bloqueada: después del pago no se puede modificar ni eliminar.',
                            ),
                      ),
                  ],
                ),
              ),
              if (pendiente && puedePagar)
                _seccionPago(
                  c,
                  sol,
                  (sol['_abierto'] as Map?)?.cast<String, dynamic>(),
                ),
              Seccion(
                titulo: 'Historial de pagos',
                child: pagos.isEmpty
                    ? const Text('Sin pagos registrados.')
                    : Column(
                        children: [
                          for (final p in pagos.reversed)
                            FichaClinica(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                _metodos[p['metodo']]?.$3 ?? Icons.payments,
                              ),
                              title: Text(
                                '${p['codigo']} · ${dinero(p['monto'])} · ${_nombresMetodo[p['metodo']] ?? p['metodo']}',
                              ),
                              subtitle: Text(
                                [
                                  fechaHora(p['created_at']),
                                  if (p['referencia_externa'] != null)
                                    p['metodo'] == 'PAYPAL_SANDBOX'
                                        ? 'Orden ${p['referencia_externa']}'
                                        : 'Comprobante ${p['referencia_externa']}',
                                  if (p['motivo_rechazo'] != null)
                                    '${p['motivo_rechazo']}',
                                ].join(' · '),
                              ),
                              trailing: EstadoChip(p['estado']),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ pago
  Widget _seccionPago(BuildContext c, Json sol, Json? abierto) {
    final mostrarSelector = abierto == null || _cambiarMetodo;
    return Seccion(
      titulo: 'Pagar ${dinero(sol['total'])}',
      accion: abierto != null && !_cambiarMetodo
          ? TextButton(
              onPressed: () => setState(() => _cambiarMetodo = true),
              child: const Text('Usar otro medio'),
            )
          : null,
      child: mostrarSelector ? _selector() : _pagoEnCurso(c, abierto),
    );
  }

  Widget _selector() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Seleccione el medio de pago (entorno de pruebas, sin dinero real):',
      ),
      const SizedBox(height: 8),
      RadioGroup<String>(
        groupValue: _metodo,
        onChanged: (v) {
          if (v != null) setState(() => _metodo = v);
        },
        child: Column(
          children: [
            for (final m in _metodosDisponibles)
              RadioListTile<String>(
                value: m['codigo'] as String,
                title: Text(
                  '${m['nombre'] ?? _metodos[m['codigo']]?.$1 ?? m['codigo']}',
                ),
                subtitle: Text(_metodos[m['codigo']]?.$2 ?? ''),
                secondary: Icon(_metodos[m['codigo']]?.$3 ?? Icons.payments),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: _enviando || _metodosDisponibles.isEmpty
                ? null
                : _iniciarPago,
            icon: _enviando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _metodo == 'PAYPAL_SANDBOX'
                        ? Icons.open_in_new
                        : Icons.arrow_forward,
                  ),
            label: Text(
              _metodo == 'PAYPAL_SANDBOX' ? 'Pagar con PayPal' : 'Continuar',
            ),
          ),
          if (_cambiarMetodo)
            TextButton(
              onPressed: () => setState(() => _cambiarMetodo = false),
              child: const Text('Cancelar'),
            ),
        ],
      ),
    ],
  );

  Widget _pagoEnCurso(BuildContext c, Json p) {
    final pagoId = p['pago_id'] as int;
    final caja = BoxDecoration(
      color: Theme.of(c).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    );
    final vence = Text(
      'Vigente hasta ${fechaHora(p['fecha_expiracion'])}.',
      style: TextStyle(color: Theme.of(c).hintColor),
    );

    if (p['metodo'] == 'PAYPAL_SANDBOX') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pago ${p['codigo']} con PayPal en proceso (orden ${p['referencia_externa'] ?? '—'}).',
          ),
          const SizedBox(height: 4),
          const Text(
            'Complete la aprobación en PayPal. Si ya la completó, verifique el pago.',
          ),
          vence,
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (p['url_checkout'] != null)
                FilledButton.icon(
                  onPressed: _enviando
                      ? null
                      : () => _irAPaypal(p['url_checkout'] as String),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Continuar en PayPal'),
                ),
              OutlinedButton.icon(
                onPressed: _enviando ? null : () => _verificar(pagoId),
                icon: const Icon(Icons.sync),
                label: const Text('Verificar pago'),
              ),
            ],
          ),
        ],
      );
    }

    final instr = ((p['instrucciones'] as Map?) ?? const {})
        .cast<String, dynamic>();
    final reportado = p['estado'] == 'PROCESANDO';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pago ${p['codigo']} por ${_nombresMetodo[p['metodo']]}.'),
        vence,
        const SizedBox(height: 8),
        if (p['metodo'] == 'QR' && _qr != null)
          Center(
            child: Container(
              padding: const EdgeInsets.all(8),
              color: Colors.white,
              child: Image.memory(
                _qr!,
                width: 220,
                height: 220,
                filterQuality: FilterQuality.none,
              ),
            ),
          ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(top: 8),
          decoration: caja,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final k in [
                'banco',
                'cuenta',
                'tipo',
                'titular',
                'identificacion',
                'referencia',
              ])
                if (instr[k] != null) Dato(_etiquetas[k]!, '${instr[k]}'),
              Dato(_etiquetas['monto']!, dinero(instr['monto'] ?? p['monto'])),
              if (instr['mensaje'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${instr['mensaje']}'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (reportado)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.hourglass_top, color: Colors.orange.shade800),
            title: Text('Comprobante ${p['referencia_externa']} enviado'),
            subtitle: const Text(
              'El laboratorio está verificando su pago. Recibirá un correo con la confirmación.',
            ),
          ),
        Text(
          reportado
              ? '¿Se equivocó? Envíe el comprobante correcto:'
              : 'Cuando haya pagado, reporte su comprobante:',
          style: Theme.of(c).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Form(
          key: _form,
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextFormField(
                  controller: _comprobante,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    sinEmojisInputFormatter,
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[A-Za-z0-9_./-]'),
                    ),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'N.º de comprobante',
                    counterText: '',
                  ),
                  validator: (v) =>
                      RegExp(r'^[A-Za-z0-9\-_/.]{4,60}$')
                          .hasMatch((v ?? '').trim())
                      ? null
                      : '4-60 letras o números',
                ),
              ),
              SizedBox(
                width: 220,
                child: TextFormField(
                  controller: _banco,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [
                    sinEmojisInputFormatter,
                    FilteringTextInputFormatter.allow(
                      RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ\u0300-\u036f' -]"),
                    ),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Banco de origen (opcional)',
                    counterText: '',
                  ),
                  validator: (v) => validarNombreOpcional(v, maximo: 80),
                ),
              ),
              FilledButton.icon(
                onPressed: _enviando ? null : () => _reportar(pagoId),
                icon: const Icon(Icons.send),
                label: const Text('Enviar comprobante'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
