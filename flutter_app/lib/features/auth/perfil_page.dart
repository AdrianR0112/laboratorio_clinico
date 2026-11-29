import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';

class PerfilPage extends StatefulWidget {
  const PerfilPage({super.key});

  @override
  State<PerfilPage> createState() => _PerfilPageState();
}

class _PerfilPageState extends State<PerfilPage> {
  final _form = GlobalKey<FormState>();
  final _actual = TextEditingController(), _nueva = TextEditingController();
  bool _enviando = false;

  @override
  void dispose() {
    _actual.dispose();
    _nueva.dispose();
    super.dispose();
  }

  Future<void> _cambiar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final ok = await ejecutar(
      context,
      () => Api.i.put(
        '/api/auth/password',
        cuerpo: {'actual': _actual.text, 'nueva': _nueva.text},
      ),
      exito: 'Contraseña actualizada',
    );
    if (!mounted) return;
    setState(() => _enviando = false);
    if (ok) {
      _actual.clear();
      _nueva.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Estructura(
      titulo: 'Mi perfil',
      child: Cargador<Json>(
        future: Api.i
            .get<Map>('/api/auth/me')
            .then((m) => m.cast<String, dynamic>()),
        builder: (c, u) {
          final p = (u['paciente'] as Map?)?.cast<String, dynamic>();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Seccion(
                titulo: 'Cuenta',
                child: Column(
                  children: [
                    Dato('Nombre', '${u['nombre_completo']}'),
                    Dato('Correo', '${u['email']}'),
                    Dato('Roles', '${u['roles']}'),
                    Dato('Último acceso', fechaHora(u['ultimo_acceso'])),
                  ],
                ),
              ),
              if (p != null)
                Seccion(
                  titulo: 'Ficha del paciente',
                  child: Column(
                    children: [
                      Dato('Cédula', '${p['cedula']}'),
                      Dato('Fecha de nacimiento', fecha(p['fecha_nacimiento'])),
                      Dato('Teléfono', '${p['telefono'] ?? '—'}'),
                      Dato('Tipo de sangre', '${p['tipo_sangre'] ?? '—'}'),
                      Dato(
                        'Alergias',
                        '${p['alergias'] ?? 'Ninguna registrada'}',
                      ),
                    ],
                  ),
                ),
              Seccion(
                titulo: 'Cambiar contraseña',
                child: Form(
                  key: _form,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: _actual,
                        inputFormatters: [sinEmojisInputFormatter],
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Contraseña actual',
                        ),
                        validator: (v) => (v ?? '').isEmpty
                            ? 'Ingrese su contraseña actual'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nueva,
                        inputFormatters: [sinEmojisInputFormatter],
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Nueva contraseña',
                        ),
                        maxLength: 128,
                        validator: validarPassword,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _enviando ? null : _cambiar,
                        child: const Text('Actualizar'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
