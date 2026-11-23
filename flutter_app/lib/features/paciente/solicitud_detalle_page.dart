import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../comun/dialogos.dart';

const _metodos = {
  'STRIPE_TEST': ('Tarjeta (Stripe modo prueba)', Icons.credit_card),
  'PAYPAL_SANDBOX': ('PayPal Sandbox', Icons.account_balance_wallet_outlined),
  'MERCADOPAGO_TEST': ('Mercado Pago (pruebas)', Icons.payments_outlined),
  'TRANSFERENCIA': ('Transferencia bancaria', Icons.account_balance_outlined),
  'QR': ('Código QR', Icons.qr_code_2),
};

const _tarjetas = {
  '4242424242424242': 'Aprobada',
  '4000000000000002': 'Declinada',
  '4000000000009995': 'Fondos insuficientes',
};

/// Detalle de una solicitud: exámenes, resultados y pagos. El paciente paga desde aquí;
/// el laboratorista puede cobrar en ventanilla.
class SolicitudDetallePage extends StatefulWidget {
  const SolicitudDetallePage({super.key, required this.id});
  final int id;

  @override
  State<SolicitudDetallePage> createState() => _SolicitudDetallePageState();
}

class _SolicitudDetallePageState extends State<SolicitudDetallePage> {
  late Future<Json> _futuro = _cargar();
  String _metodo = 'STRIPE_TEST';
  String? _clave; // Idempotency-Key del intento actual (se reutiliza si el usuario reintenta)
  bool _enviando = false;
  Json? _checkout;

  Future<Json> _cargar() async => (await Api.i.get<Map>('/api/solicitudes/${widget.id}')).cast<String, dynamic>();
  void _recargar() => setState(() => _futuro = _cargar());

  Future<void> _iniciarPago(String metodo) async {
    setState(() => _enviando = true);
    _clave ??= Api.i.nuevaClaveIdempotencia();
    await ejecutar(context, () async {
      final r = await Api.i.post<Map>('/api/pagos', cuerpo: {'solicitud_id': widget.id, 'metodo': metodo}, idempotencia: _clave);
      _checkout = {'pago': r['pago'], ...?(r['checkout'] as Map?)?.cast<String, dynamic>()};
      final url = _checkout!['url'] as String?;
      if (_checkout!['modo'] == 'STRIPE_TEST' && url != null) await launchUrl(Uri.parse(url));
    });
    if (mounted) setState(() => _enviando = false);
    _recargar();
  }

  Future<void> _simular(int pagoId, String tarjeta) async {
    setState(() => _enviando = true);
    final ok = await ejecutar(context, () async {
      final r = await Api.i.post<Map>('/api/pagos/$pagoId/simular', cuerpo: {'tarjeta_prueba': tarjeta});
      final pago = r['pago'] as Map;
      if (!mounted) return;
      if (pago['estado'] == 'APROBADO') {
        mostrarMensaje(context, 'Pago aprobado. Le enviamos la confirmación por correo.');
      } else {
        mostrarMensaje(context, 'Pago ${pago['estado']}: ${pago['motivo_rechazo']}. Puede intentar de nuevo.', error: true);
      }
    });
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _checkout = null;
      _clave = null; // el intento terminó: el próximo pago es un intento nuevo
    });
    if (ok) _recargar();
  }

  /// Cobro en ventanilla (laboratorista): registra el pago y confirma el comprobante.
  Future<void> _cobrarVentanilla(String metodo) async {
    final comprobante = await dialogoTexto(context, 'Cobro en ventanilla ($metodo)', 'Número de comprobante / recibo', minimo: 2, lineas: 1);
    if (comprobante == null || !mounted) return;
    await ejecutar(context, () async {
      final r = await Api.i.post<Map>('/api/pagos', cuerpo: {'solicitud_id': widget.id, 'metodo': metodo},
          idempotencia: Api.i.nuevaClaveIdempotencia());
      final pagoId = (r['pago'] as Map)['pago_id'];
      await Api.i.post('/api/pagos/$pagoId/confirmar-manual', cuerpo: {'aprobado': true, 'comprobante': comprobante});
    }, exito: 'Pago registrado y confirmado');
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final esPaciente = s.rolPrincipal == 'PACIENTE';
    return Estructura(
      titulo: 'Solicitud de exámenes',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Cargador<Json>(
        future: _futuro,
        onReintentar: _recargar,
        builder: (c, sol) {
          final pagos = (sol['pagos'] as List).cast<Map>();
          final pendiente = sol['estado'] == 'PENDIENTE_PAGO';
          final abierto = pagos.where((p) => ['PENDIENTE', 'PROCESANDO'].contains(p['estado'])).toList();
          return ListView(padding: const EdgeInsets.all(16), children: [
            Seccion(
              titulo: '${sol['codigo']}',
              accion: EstadoChip(sol['estado']),
              child: Column(children: [
                Dato('Paciente', '${sol['paciente']} (${sol['cedula']})'),
                if (sol['medico_solicitante'] != null && '${sol['medico_solicitante']}'.trim().isNotEmpty)
                  Dato('Médico solicitante', '${sol['medico_solicitante']}'),
                Dato('Prioridad', '${sol['prioridad']}'),
                Dato('Creada', fechaHora(sol['created_at'])),
                Dato('Total', dinero(sol['total'])),
              ]),
            ),
            Seccion(
              titulo: 'Exámenes',
              child: Column(children: [
                for (final e in (sol['examenes'] as List).cast<Map>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.science_outlined),
                    title: Text('${e['nombre']}'),
                    subtitle: Text('${dinero(e['precio_unitario'])}${e['codigo_muestra'] != null ? ' · Muestra ${e['codigo_muestra']}' : ''}'),
                    trailing: e['resultado_id'] != null
                        ? FilledButton.tonal(onPressed: () => context.go('/resultados/${e['resultado_id']}'), child: const Text('Ver resultado'))
                        : EstadoChip(e['estado']),
                  ),
              ]),
            ),
            if (pendiente && esPaciente) _seccionPago(c, abierto),
            if (pendiente && !esPaciente && s.rolPrincipal == 'LABORATORISTA')
              Seccion(
                titulo: 'Cobro en ventanilla',
                child: Wrap(spacing: 8, children: [
                  for (final m in ['EFECTIVO', 'TRANSFERENCIA', 'QR'])
                    OutlinedButton(onPressed: () => _cobrarVentanilla(m), child: Text(m)),
                ]),
              ),
            Seccion(
              titulo: 'Historial de pagos',
              child: pagos.isEmpty
                  ? const Text('Sin pagos registrados.')
                  : Column(children: [
                      for (final p in pagos)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(_metodos[p['metodo']]?.$2 ?? Icons.payments),
                          title: Text('${p['codigo']} · ${dinero(p['monto'])} · ${p['metodo']}'),
                          subtitle: Text('${fechaHora(p['created_at'])}${p['motivo_rechazo'] != null ? ' · ${p['motivo_rechazo']}' : ''}'),
                          trailing: EstadoChip(p['estado']),
                        ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _seccionPago(BuildContext c, List<Map> abiertos) {
    // Intento en curso: recién creado (_checkout) o uno abierto con referencia del sandbox
    final pagoAbierto = _checkout?['pago'] as Map? ??
        abiertos.cast<Map?>().firstWhere((p) => true, orElse: () => null);
    final esSandbox = pagoAbierto != null && ['STRIPE_TEST', 'PAYPAL_SANDBOX', 'MERCADOPAGO_TEST'].contains(pagoAbierto['metodo']);
    final esManual = pagoAbierto != null && ['TRANSFERENCIA', 'QR'].contains(pagoAbierto['metodo']);
    final instr = _checkout?['instrucciones'];

    return Seccion(
      titulo: 'Pagar',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (pagoAbierto == null) ...[
          const Text('Seleccione el medio de pago (entorno de pruebas, sin dinero real):'),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _metodo,
            onChanged: (v) => setState(() => _metodo = v!),
            child: Column(children: [
              for (final m in _metodos.entries)
                RadioListTile<String>(value: m.key, title: Text(m.value.$1), secondary: Icon(m.value.$2), dense: true),
            ]),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _enviando ? null : () => _iniciarPago(_metodo),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Continuar con el pago'),
          ),
        ] else if (esSandbox) ...[
          Text('Pago ${pagoAbierto['codigo']} por ${dinero(pagoAbierto['monto'])} en proceso (${pagoAbierto['metodo']}).'),
          const SizedBox(height: 8),
          const Text('Pasarela de pruebas: elija una tarjeta de prueba para simular la respuesta del banco.'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in _tarjetas.entries)
              OutlinedButton.icon(
                onPressed: _enviando ? null : () => _simular(pagoAbierto['pago_id'] as int, t.key),
                icon: const Icon(Icons.credit_card),
                label: Text('${t.key.substring(0, 4)} •••• ${t.key.substring(12)}  (${t.value})'),
              ),
          ]),
        ] else if (esManual) ...[
          Text('Pago ${pagoAbierto['codigo']} por ${dinero(pagoAbierto['monto'])} pendiente de verificación (${pagoAbierto['metodo']}).'),
          const SizedBox(height: 8),
          if (instr is Map)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Theme.of(c).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in instr.entries) Dato('${e.key}', '${e.value}'),
              ]),
            ),
          const SizedBox(height: 8),
          const Text('El laboratorio confirmará su pago al verificar el comprobante.'),
        ] else
          Text('Pago ${pagoAbierto['codigo']} en estado ${pagoAbierto['estado']}.'),
      ]),
    );
  }
}
