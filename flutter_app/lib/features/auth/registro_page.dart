import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';
import '../../validador/validadores.dart';

class RegistroPage extends StatefulWidget {
  const RegistroPage({super.key});

  @override
  State<RegistroPage> createState() => _RegistroPageState();
}

class _RegistroPageState extends State<RegistroPage> {
  final _form = GlobalKey<FormState>();
  final _c = {
    for (final k in [
      'email',
      'password',
      'password2',
      'cedula',
      'nombres',
      'apellidos',
      'telefono',
      'direccion',
      'alergias',
      'contacto',
    ])
      k: TextEditingController(),
  };
  DateTime? _fnac;
  String? _sexo, _sangre;
  bool _cargando = false;

  @override
  void dispose() {
    for (final controller in _c.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _registrar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _cargando = true);
    String t(String k) => _c[k]!.text.trim();
    final ok = await ejecutar(context, () async {
      await Api.i.post(
        '/api/auth/registro',
        cuerpo: {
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
        },
      );
      await Api.i.login(t('email'), _c['password']!.text);
    }, exito: 'Cuenta creada. ¡Bienvenido!');
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) context.go('/paciente');
  }

  Widget _campo(
    String k,
    String etiqueta, {
    String? Function(String?)? validator,
    bool oculto = false,
    TextInputType? teclado,
    String? ayuda,
    int? maxLength,
    List<TextInputFormatter>? formatters,
    TextCapitalization capitalizacion = TextCapitalization.none,
  }) {
    return TextFormField(
      key: ValueKey(k),
      controller: _c[k],
      obscureText: oculto,
      keyboardType: teclado,
      inputFormatters: [sinEmojisInputFormatter, ...?formatters],
      textCapitalization: capitalizacion,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: etiqueta,
        helperText: ayuda,
        helperMaxLines: 3,
        counterText: '',
        floatingLabelBehavior: k == 'contacto'
            ? FloatingLabelBehavior.always
            : FloatingLabelBehavior.auto,
      ),
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fila = MediaQuery.sizeOf(context).width > 640;
    Widget par(Widget a, Widget b) => fila
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          )
        : Column(children: [a, const SizedBox(height: 18), b]);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
        title: const Text('Registro de paciente'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 8, bottom: 12),
                  child: MigasPan(items: [('Inicio', '/'), ('Crear cuenta', null)]),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                  key: _form,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Datos personales',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 18),
                      par(
                        _campo(
                          'cedula',
                          'Cédula',
                          teclado: TextInputType.number,
                          formatters: [FilteringTextInputFormatter.digitsOnly],
                          maxLength: 10,
                          validator: validarCedula,
                        ),
                        FormField<DateTime>(
                          initialValue: _fnac,
                          validator: (v) => v == null
                              ? 'Seleccione la fecha de nacimiento'
                              : null,
                          builder: (field) => InkWell(
                            onTap: () async {
                              final d = await showDatePicker(
                                context: context,
                                firstDate: DateTime(1900),
                                lastDate: DateTime.now(),
                                initialDate: _fnac ?? DateTime(1995),
                              );
                              if (d != null) {
                                setState(() => _fnac = d);
                                field.didChange(d);
                              }
                            },
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Fecha de nacimiento',
                                suffixIcon: const Icon(Icons.calendar_today),
                                errorText: field.errorText,
                              ),
                              child: Text(
                                _fnac == null
                                    ? 'Seleccione una fecha'
                                    : fecha(_fnac!.toIso8601String()),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      par(
                        _campo(
                          'nombres',
                          'Nombres',
                          formatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ\u0300-\u036f' -]"),
                            ),
                          ],
                          maxLength: 100,
                          capitalizacion: TextCapitalization.words,
                          validator: (v) => validarNombre(
                            v,
                            etiqueta: 'El nombre',
                            maximo: 100,
                          ),
                        ),
                        _campo(
                          'apellidos',
                          'Apellidos',
                          formatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ\u0300-\u036f' -]"),
                            ),
                          ],
                          maxLength: 100,
                          capitalizacion: TextCapitalization.words,
                          validator: (v) => validarNombre(
                            v,
                            etiqueta: 'El apellido',
                            maximo: 100,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      par(
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _sexo,
                          decoration: const InputDecoration(labelText: 'Sexo'),
                          items: const [
                            DropdownMenuItem(
                              value: 'F',
                              child: Text('Femenino'),
                            ),
                            DropdownMenuItem(
                              value: 'M',
                              child: Text('Masculino'),
                            ),
                            DropdownMenuItem(value: 'O', child: Text('Otro')),
                          ],
                          onChanged: (v) => setState(() => _sexo = v),
                          validator: (v) =>
                              v == null ? 'Seleccione una opción' : null,
                        ),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _sangre,
                          decoration: const InputDecoration(
                            labelText: 'Tipo de sangre (opcional)',
                          ),
                          items: [
                            for (final t in [
                              'A+',
                              'A-',
                              'B+',
                              'B-',
                              'AB+',
                              'AB-',
                              'O+',
                              'O-',
                            ])
                              DropdownMenuItem(value: t, child: Text(t)),
                          ],
                          onChanged: (v) => setState(() => _sangre = v),
                        ),
                      ),
                      const SizedBox(height: 18),
                      par(
                        _campo(
                          'telefono',
                          'Teléfono (opcional)',
                          teclado: TextInputType.phone,
                          formatters: [FilteringTextInputFormatter.digitsOnly],
                          maxLength: 10,
                          validator: validarTelefono,
                        ),
                        _campo(
                          'direccion',
                          'Dirección (opcional)',
                          maxLength: 250,
                          validator: (v) =>
                              validarTextoOpcional(v, maximo: 250),
                        ),
                      ),
                      const SizedBox(height: 18),
                      par(
                        _campo(
                          'alergias',
                          'Alergias (opcional)',
                          maxLength: 500,
                          validator: (v) =>
                              validarTextoOpcional(v, maximo: 500),
                        ),
                        _campo(
                          'contacto',
                          'Contacto de emergencia (opcional)',
                          maxLength: 150,
                          validator: (v) =>
                              validarTextoOpcional(v, maximo: 150),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Text(
                        'Cuenta de acceso',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 18),
                      _campo(
                        'email',
                        'Correo electrónico',
                        teclado: TextInputType.emailAddress,
                        maxLength: 150,
                        validator: validarEmail,
                        ayuda: 'Recibirá aquí las confirmaciones de citas, pagos y resultados',
                      ),
                      const SizedBox(height: 18),
                      par(
                        _campo(
                          'password',
                          'Contraseña',
                          oculto: true,
                          maxLength: 128,
                          validator: validarPassword,
                        ),
                        _campo(
                          'password2',
                          'Repita la contraseña',
                          oculto: true,
                          maxLength: 128,
                          validator: (v) => (v ?? '').isEmpty
                              ? 'Confirme la contraseña'
                              : v == _c['password']!.text
                              ? null
                              : 'Las contraseñas no coinciden',
                        ),
                      ),
                      const SizedBox(height: 32),
                      FilledButton(
                        onPressed: _cargando ? null : _registrar,
                        child: _cargando
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Crear cuenta'),
                      ),
                    ],
                  ),
                ),
              ),
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
