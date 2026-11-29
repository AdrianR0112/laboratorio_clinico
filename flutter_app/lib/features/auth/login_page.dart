import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.volver});
  final String? volver;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pwd = TextEditingController();
  bool _cargando = false, _ver = false;

  Future<void> _ingresar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _cargando = true);
    final ok = await ejecutar(context, () => Api.i.login(_email.text.trim(), _pwd.text));
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) {
      final s = Sesion.instancia;
      final v = widget.volver;
      final destino = (v != null && v.startsWith('/') && (v.startsWith('/paciente') || v.startsWith('/resultados/') || v.startsWith('/tratamientos/')))
          ? v
          : s.rutaInicio;
      context.go(destino);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/'))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Form(
                  key: _form,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Icon(Icons.biotech, size: 48),
                    const SizedBox(height: 8),
                    Text(nombreApp, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                    const Text('Portal del paciente', textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Correo electrónico', prefixIcon: Icon(Icons.email_outlined)),
                      validator: (v) => (v == null || !v.contains('@')) ? 'Ingrese un correo válido' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _pwd,
                      obscureText: !_ver,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                            icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                            onPressed: () => setState(() => _ver = !_ver)),
                      ),
                      validator: (v) => (v == null || v.isEmpty) ? 'Ingrese la contraseña' : null,
                      onFieldSubmitted: (_) => _ingresar(),
                    ),
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _cargando ? null : _ingresar,
                      child: _cargando
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Ingresar'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: () => context.go('/registro'), child: const Text('¿Paciente nuevo? Crear cuenta')),
                    const SizedBox(height: 4),
                    Text('¿Es personal del laboratorio? Use el sistema transaccional: $urlSistemaTransaccional',
                        textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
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
