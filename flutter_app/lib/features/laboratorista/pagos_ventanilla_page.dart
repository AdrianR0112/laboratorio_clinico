import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../comun/dialogos.dart';

/// Pagos por transferencia / QR / efectivo pendientes de verificación del comprobante.
class PagosVentanillaPage extends StatefulWidget {
  const PagosVentanillaPage({super.key});

  @override
  State<PagosVentanillaPage> createState() => _PagosVentanillaPageState();
}

class _PagosVentanillaPageState extends State<PagosVentanillaPage> {
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() async {
    final xs = await Api.i.items('/api/pagos', query: {'estado': 'PENDIENTE'});
    return xs.where((p) => ['TRANSFERENCIA', 'QR', 'EFECTIVO'].contains(p['metodo'])).toList();
  }

  void _recargar() => setState(() => _futuro = _cargar());

  Future<void> _resolver(Json p, bool aprobado) async {
    final texto = await dialogoTexto(context, aprobado ? 'Confirmar pago ${p['codigo']}' : 'Rechazar pago ${p['codigo']}',
        aprobado ? 'Número de comprobante' : 'Motivo del rechazo', minimo: 2, lineas: 1);
    if (texto == null || !mounted) return;
    await ejecutar(context, () => Api.i.post('/api/pagos/${p['pago_id']}/confirmar-manual', cuerpo: {
          'aprobado': aprobado,
          if (aprobado) 'comprobante': texto else 'motivo': texto,
        }), exito: aprobado ? 'Pago aprobado; se notificó al paciente' : 'Pago rechazado');
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Pagos por verificar',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Cargador<List<Json>>(
        future: _futuro,
        esVacio: (l) => l.isEmpty,
        vacio: 'No hay transferencias ni pagos QR pendientes de verificación.',
        builder: (c, xs) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final p in xs)
            Card(
              child: ListTile(
                leading: Icon(p['metodo'] == 'QR' ? Icons.qr_code_2 : Icons.account_balance_outlined),
                title: Text('${p['codigo']} · ${dinero(p['monto'])} · ${p['metodo']}'),
                subtitle: Text('${p['paciente']} (CI ${p['cedula']}) · ${p['solicitud_codigo']} · ${fechaHora(p['created_at'])}'),
                onTap: () => context.go('/solicitudes/${p['solicitud_id']}'),
                trailing: Wrap(spacing: 8, children: [
                  OutlinedButton(onPressed: () => _resolver(p, false), child: const Text('Rechazar')),
                  FilledButton(onPressed: () => _resolver(p, true), child: const Text('Confirmar')),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
