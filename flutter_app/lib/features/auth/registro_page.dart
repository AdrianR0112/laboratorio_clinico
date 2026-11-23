import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

/// Validaciones equivalentes a las de la API (RegistroSchema).
String? validarPassword(String? v) {
  if (v == null || v.length < 8) return 'Mínimo 8 caracteres';
  if (!RegExp(r'[A-Z]').hasMatch(v) || !RegExp(r'[a-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) {
    return 'Debe tener mayúsculas, minúsculas y números';
  }
  return null;
}

class RegistroPage extends StatefulWidget {
  const RegistroPage({super.key});

  @override
  State<RegistroPage> createState() => _RegistroPageState();
}

class _RegistroPageState extends State<RegistroPage> {
  final _form = GlobalKey<FormState>();
  final _c = {for (final k in ['email', 'password', 'password2', 'cedula', 'nombres', 'apellidos', 'telefono', 'direccion', 'alergias', 'contacto']) k: TextEditingController()};
  DateTime? _fnac;
  String? _sexo, _sangre;
  bool _cargando = false;

  Future<void> _registrar() async {
    if (!_form.currentState!.validate()) return;
    if (_fnac == null) {
      mostrarMensaje(context, 'Seleccione la fecha de nacimiento', error: true);
      return;
    }
    setState(() => _cargando = true);
    String t(String k) => _c[k]!.text.trim();
    final ok = await ejecutar(context, () async {
      await Api.i.post('/api/auth/registro', cuerpo: {
        'email': t('email'),
        'password': _c['password']!.text,
        'cedula': t('cedula'),
        'nombres': t('nombres'),
        'apellidos': t('apellidos'),
        'fecha_nacimiento': isoFecha(_fnac!),
        'sexo': _sexo,
        if (t('telefono').isNotEmpty) 'telefono': t('telefono'),
        if (t('direccion').isNotEmpty) 'direccion': t('direccion'),
        if (_sangre != null) 'tipo_sangre': _sangre,
        if (t('alergias').isNotEmpty) 'alergias': t('alergias'),
        if (t('contacto').isNotEmpty) 'contacto_emergencia': t('contacto'),
      });
      await Api.i.login(t('email'), _c['password']!.text);
    }, exito: 'Cuenta creada. ¡Bienvenido!');
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) context.go('/paciente');
  }

  Widget _campo(String k, String etiqueta, {String? Function(String?)? validator, bool oculto = false,
      TextInputType? teclado, String? ayuda}) {
    return TextFormField(
      controller: _c[k],
      obscureText: oculto,
      keyboardType: teclado,
      decoration: InputDecoration(labelText: etiqueta, helperText: ayuda),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    String? req(String? v) => (v == null || v.trim().isEmpty) ? 'Obligatorio' : null;
    final fila = MediaQuery.sizeOf(context).width > 640;
    Widget par(Widget a, Widget b) => fila
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
        : Column(children: [a, const SizedBox(height: 12), b]);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/login')),
        title: const Text('Registro de paciente'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _form,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Datos personales', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    par(
                      _campo('cedula', 'Cédula', teclado: TextInputType.number,
                          validator: (v) => RegExp(r'^\d{10}$').hasMatch(v ?? '') ? null : '10 dígitos numéricos'),
                      InkWell(
                        onTap: () async {
                          final d = await showDatePicker(
                              context: context,
                              firstDate: DateTime(1900),
                              lastDate: DateTime.now(),
                              initialDate: _fnac ?? DateTime(1995));
                          if (d != null) setState(() => _fnac = d);
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(labelText: 'Fecha de nacimiento', suffixIcon: Icon(Icons.calendar_today)),
                          child: Text(_fnac == null ? 'Seleccionar' : fecha(_fnac!.toIso8601String())),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    par(_campo('nombres', 'Nombres', validator: req), _campo('apellidos', 'Apellidos', validator: req)),
                    const SizedBox(height: 12),
                    par(
                      DropdownButtonFormField<String>(
                        initialValue: _sexo,
                        decoration: const InputDecoration(labelText: 'Sexo'),
                        items: const [
                          DropdownMenuItem(value: 'F', child: Text('Femenino')),
                          DropdownMenuItem(value: 'M', child: Text('Masculino')),
                          DropdownMenuItem(value: 'O', child: Text('Otro')),
                        ],
                        onChanged: (v) => setState(() => _sexo = v),
                        validator: (v) => v == null ? 'Obligatorio' : null,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _sangre,
                        decoration: const InputDecoration(labelText: 'Tipo de sangre (opcional)'),
                        items: [for (final t in ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']) DropdownMenuItem(value: t, child: Text(t))],
                        onChanged: (v) => setState(() => _sangre = v),
                      ),
                    ),
                    const SizedBox(height: 12),
                    par(
                      _campo('telefono', 'Teléfono (opcional)', teclado: TextInputType.phone,
                          validator: (v) => (v == null || v.isEmpty || RegExp(r'^0\d{8,9}$').hasMatch(v)) ? null : 'Ej: 0991234567'),
                      _campo('direccion', 'Dirección (opcional)'),
                    ),
                    const SizedBox(height: 12),
                    par(_campo('alergias', 'Alergias (opcional)'), _campo('contacto', 'Contacto de emergencia (opcional)')),
                    const SizedBox(height: 24),
                    Text('Cuenta de acceso', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    _campo('email', 'Correo electrónico', teclado: TextInputType.emailAddress,
                        validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v ?? '') ? null : 'Correo inválido',
                        ayuda: 'Recibirá aquí las confirmaciones de citas, pagos y resultados'),
                    const SizedBox(height: 12),
                    par(
                      _campo('password', 'Contraseña', oculto: true, validator: validarPassword),
                      _campo('password2', 'Repita la contraseña', oculto: true,
                          validator: (v) => v == _c['password']!.text ? null : 'No coincide'),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _cargando ? null : _registrar,
                      child: _cargando
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Crear cuenta'),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
