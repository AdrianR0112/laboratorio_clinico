import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';

const _dias = ['', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

/// Portal público: información del laboratorio, horarios y acceso.
class InicioPage extends StatelessWidget {
  const InicioPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Sesion.instancia;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text(nombreApp),
        actions: [
          TextButton.icon(onPressed: () => context.go('/catalogo'), icon: const Icon(Icons.list_alt), label: const Text('Exámenes')),
          const SizedBox(width: 8),
          if (s.autenticado)
            FilledButton.icon(onPressed: () => context.go(s.rutaInicio), icon: const Icon(Icons.dashboard), label: const Text('Mi panel'))
          else ...[
            OutlinedButton(onPressed: () => context.go('/registro'), child: const Text('Crear cuenta')),
            const SizedBox(width: 8),
            FilledButton(onPressed: () => context.go('/login'), child: const Text('Ingresar')),
          ],
          const SizedBox(width: 16),
        ],
      ),
      body: Cargador<Json>(
        future: Api.i.get<Map>('/api/publico/laboratorio').then((m) => m.cast<String, dynamic>()),
        builder: (c, lab) => ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: tema.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.biotech, size: 48, color: tema.colorScheme.onPrimaryContainer),
                      const SizedBox(height: 12),
                      Text('${lab['nombre'] ?? nombreApp}', style: tema.textTheme.headlineMedium),
                      const SizedBox(height: 8),
                      Text('${lab['descripcion'] ?? ''}', style: tema.textTheme.bodyLarge),
                      const SizedBox(height: 20),
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        FilledButton.icon(
                            onPressed: () => context.go(s.autenticado ? '/paciente/reservar' : '/login?volver=/paciente/reservar'),
                            icon: const Icon(Icons.event_available),
                            label: const Text('Reservar una cita')),
                        OutlinedButton.icon(
                            onPressed: () => context.go(s.autenticado ? '/paciente/resultados' : '/login?volver=/paciente/resultados'),
                            icon: const Icon(Icons.science_outlined),
                            label: const Text('Consultar mis resultados')),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  Wrap(spacing: 16, runSpacing: 16, children: [
                    SizedBox(
                      width: 480,
                      child: Seccion(
                        titulo: 'Contacto',
                        child: Column(children: [
                          Dato('Dirección', '${lab['direccion'] ?? '—'}'),
                          Dato('Teléfono', '${lab['telefono'] ?? '—'}'),
                          Dato('Correo', '${lab['email'] ?? '—'}'),
                          Dato('Horario', '${lab['horario_texto'] ?? '—'}'),
                        ]),
                      ),
                    ),
                    SizedBox(
                      width: 480,
                      child: Seccion(
                        titulo: 'Horarios de atención',
                        child: Column(children: [
                          for (final h in ((lab['horarios'] as List?) ?? const []).cast<Map>())
                            Dato(_dias[h['dia_semana'] as int], '${hora(h['hora_inicio'])} – ${hora(h['hora_fin'])}'),
                        ]),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
