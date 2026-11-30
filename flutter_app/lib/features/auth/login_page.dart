import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/ui.dart';
import '../../theme/app_colors.dart';
import '../../validador/validadores.dart';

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

  @override
  void dispose() {
    _email.dispose();
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _ingresar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _cargando = true);
    final ok = await ejecutar(
      context,
      () => Api.i.login(_email.text.trim(), _pwd.text),
    );
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) {
      final s = Sesion.instancia;
      final v = widget.volver;
      final destino =
          (v != null &&
              v.startsWith('/') &&
              (v.startsWith('/paciente') ||
                  v.startsWith('/resultados/') ||
                  v.startsWith('/tratamientos/')))
          ? v
          : s.rutaInicio;
      context.go(destino);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final padding = wide ? 48.0 : 24.0;
    final identity = Container(
      padding: EdgeInsets.all(padding),
      decoration: const BoxDecoration(gradient: AppColors.brandGradient),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.onPrimary.withValues(alpha: 0.10),
                  border: Border.all(
                    color: AppColors.onBrand.withValues(alpha: 0.25),
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.biotech,
                  size: 30,
                  color: AppColors.onPrimary,
                ),
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Text(
                  nombreApp,
                  style: TextStyle(
                    color: AppColors.onPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: wide ? 64 : 28),
          Text(
            'Portal del paciente',
            style: TextStyle(
              color: AppColors.onPrimary,
              fontSize: wide ? 48 : 30,
              fontWeight: FontWeight.w700,
              height: 1.12,
              letterSpacing: -1,
            ),
          ),
          if (wide) ...[
            const SizedBox(height: 40),
            for (final item in const [
              (Icons.event_available_outlined, 'Reservar cita'),
              (Icons.science_outlined, 'Mis resultados'),
              (Icons.medication_outlined, 'Mis tratamientos'),
            ])
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: AppColors.onBrand.withValues(alpha: 0.22),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(item.$1, color: AppColors.onBrand, size: 26),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Text(
                        item.$2,
                        style: const TextStyle(
                          color: AppColors.onPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
    final form = Padding(
      padding: EdgeInsets.all(padding),
      child: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.patientsBackground,
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(
                  Icons.person_outline,
                  color: AppColors.primary,
                  size: 30,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Ingresar',
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(fontSize: wide ? 36 : 30, letterSpacing: -0.7),
            ),
            const SizedBox(height: 36),
            TextFormField(
              controller: _email,
              inputFormatters: [sinEmojisInputFormatter],
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'Correo electrónico',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                counterText: '',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                prefixIcon: Icon(Icons.email_outlined),
              ),
              maxLength: 150,
              validator: validarEmail,
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _pwd,
              inputFormatters: [sinEmojisInputFormatter],
              obscureText: !_ver,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Contraseña',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _ver = !_ver),
                ),
              ),
              maxLength: 128,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Ingrese la contraseña';
                if (v.length > 128) return 'Máximo 128 caracteres';
                return null;
              },
              onFieldSubmitted: (_) => _ingresar(),
            ),
            const SizedBox(height: 32),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                textStyle: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _cargando ? null : _ingresar,
              child: _cargando
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Ingresar'),
                        SizedBox(width: 12),
                        Icon(Icons.arrow_forward, size: 20),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.go('/registro'),
              child: const Text('¿Paciente nuevo? Crear cuenta'),
            ),
            const SizedBox(height: 4),
            Container(
              margin: const EdgeInsets.only(top: 20),
              padding: const EdgeInsets.only(top: 24),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.badge_outlined, color: AppColors.brandTeal),
                  SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      '¿Es personal del laboratorio? Use el sistema transaccional: $urlSistemaTransaccional',
                      style: TextStyle(
                        color: AppColors.loginDescription,
                        fontSize: 14,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 32 : 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1160),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(wide ? 28 : 16),
              child: ColoredBox(
                color: AppColors.surface,
                child: wide
                    ? IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 9, child: identity),
                            Expanded(flex: 11, child: form),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [identity, form],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
