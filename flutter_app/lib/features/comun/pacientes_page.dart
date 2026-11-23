import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../paciente/reservar_page.dart';
import 'dialogos.dart';

/// Búsqueda de pacientes (médico y laboratorista).
class PacientesPage extends StatefulWidget {
  const PacientesPage({super.key});

  @override
  State<PacientesPage> createState() => _PacientesPageState();
}

class _PacientesPageState extends State<PacientesPage> {
  String _buscar = '';
  Timer? _espera;
  late Future<List<Json>> _futuro = _cargar();

  Future<List<Json>> _cargar() => Api.i.items('/api/pacientes', query: {'buscar': _buscar, 'size': 50});

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Pacientes',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por cédula o nombre'),
            onChanged: (v) {
              _espera?.cancel();
              _espera = Timer(const Duration(milliseconds: 400), () => setState(() {
                    _buscar = v.trim();
                    _futuro = _cargar();
                  }));
            },
          ),
        ),
        Expanded(
          child: Cargador<List<Json>>(
            future: _futuro,
            esVacio: (l) => l.isEmpty,
            vacio: 'Sin coincidencias.',
            builder: (c, xs) => ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final p in xs)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text('${p['nombres']}'[0])),
                    title: Text('${p['nombre_completo']}'),
                    subtitle: Text('CI ${p['cedula']} · ${fecha(p['fecha_nacimiento'])} · ${p['sexo']}'
                        '${p['tipo_sangre'] != null ? ' · ${p['tipo_sangre']}' : ''}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go('/pacientes/${p['id']}'),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Ficha del paciente: datos, solicitudes, resultados y tratamientos + acciones del personal.
class PacienteFichaPage extends StatefulWidget {
  const PacienteFichaPage({super.key, required this.id});
  final int id;

  @override
  State<PacienteFichaPage> createState() => _PacienteFichaPageState();
}

class _PacienteFichaPageState extends State<PacienteFichaPage> {
  late Future<List<Object>> _futuro = _cargar();

  Future<List<Object>> _cargar() => Future.wait<Object>([
        Api.i.get<Map>('/api/pacientes/${widget.id}'),
        Api.i.items('/api/solicitudes', query: {'paciente_id': widget.id}),
        Api.i.items('/api/resultados', query: {'paciente_id': widget.id}),
        Api.i.items('/api/tratamientos', query: {'paciente_id': widget.id}),
      ]);

  void _recargar() => setState(() => _futuro = _cargar());

  @override
  Widget build(BuildContext context) {
    final rol = Sesion.instancia.rolPrincipal;
    return Estructura(
      titulo: 'Ficha del paciente',
      acciones: [IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh))],
      child: Cargador<List<Object>>(
        future: _futuro,
        onReintentar: _recargar,
        builder: (c, d) {
          final p = (d[0] as Map).cast<String, dynamic>();
          final sols = d[1] as List<Json>, res = d[2] as List<Json>, trs = d[3] as List<Json>;
          final nombre = '${p['nombre_completo']}';
          return DefaultTabController(
            length: 3,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Seccion(
                  titulo: nombre,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 24, children: [
                      Text('CI ${p['cedula']}'),
                      Text('Nacimiento ${fecha(p['fecha_nacimiento'])}'),
                      Text('Sexo ${p['sexo']}'),
                      Text('Sangre ${p['tipo_sangre'] ?? '—'}'),
                      Text('Tel. ${p['telefono'] ?? '—'}'),
                    ]),
                    if (p['alergias'] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Alergias: ${p['alergias']}', style: TextStyle(color: Theme.of(c).colorScheme.error)),
                      ),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final s = await dialogoNuevaSolicitud(context, pacienteId: widget.id, pacienteNombre: nombre);
                          if (s != null && context.mounted) context.go('/solicitudes/${s['solicitud_id']}');
                        },
                        icon: const Icon(Icons.add_task),
                        label: const Text('Nueva solicitud de exámenes'),
                      ),
                      if (rol == 'MEDICO')
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final t = await dialogoNuevoTratamiento(context, pacienteId: widget.id, pacienteNombre: nombre);
                            if (t != null && context.mounted) context.go('/tratamientos/${t['tratamiento_id']}');
                          },
                          icon: const Icon(Icons.medication),
                          label: const Text('Nuevo tratamiento'),
                        ),
                      if (rol == 'LABORATORISTA')
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => ReservarPage(pacienteId: widget.id, pacienteNombre: nombre)));
                            _recargar();
                          },
                          icon: const Icon(Icons.event_available),
                          label: const Text('Reservar cita (ventanilla)'),
                        ),
                    ]),
                  ]),
                ),
              ),
              TabBar(tabs: [
                Tab(text: 'Solicitudes (${sols.length})'),
                Tab(text: 'Resultados (${res.length})'),
                Tab(text: 'Tratamientos (${trs.length})'),
              ]),
              Expanded(
                child: TabBarView(children: [
                  ListView(children: [
                    for (final s in sols)
                      ListTile(
                        title: Text('${s['codigo']} · ${s['total_examenes']} exámenes · ${dinero(s['total'])}'),
                        subtitle: Text(fechaHora(s['created_at'])),
                        trailing: EstadoChip(s['estado']),
                        onTap: () => context.go('/solicitudes/${s['solicitud_id']}'),
                      ),
                  ]),
                  ListView(children: [
                    for (final r in res)
                      ListTile(
                        title: Text('${r['examen']}'),
                        subtitle: Text('${r['solicitud_codigo']} · ${fechaHora(r['fecha_resultado'])}'),
                        trailing: EstadoChip(r['estado']),
                        onTap: () => context.go('/resultados/${r['resultado_id']}'),
                      ),
                  ]),
                  ListView(children: [
                    for (final t in trs)
                      ListTile(
                        title: Text('${t['diagnostico']}'),
                        subtitle: Text('Dr(a). ${t['medico']} · ${fecha(t['fecha_inicio'])}'),
                        trailing: EstadoChip(t['estado']),
                        onTap: () => context.go('/tratamientos/${t['tratamiento_id']}'),
                      ),
                  ]),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}
