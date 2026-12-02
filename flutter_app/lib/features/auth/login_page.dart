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
    final anchoVentana = MediaQuery.sizeOf(context).width;
    final wide = anchoVentana >= 1000;
    final padding = wide ? 48.0 : 24.0;
    final anchoTarjeta = (anchoVentana - (wide ? 64 : 32)).clamp(0.0, 1160.0);
    final anchoContenidoBoton =
        (wide ? anchoTarjeta / 2 : anchoTarjeta) - 2 * padding - 40;
    final escalaTexto = MediaQuery.textScalerOf(context).scale(1);
    final textoBoton = anchoContenidoBoton < 320 * escalaTexto
        ? 'Ingresar'
        : 'Ingresar al portal';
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombreApp,
                      style: TextStyle(
                        color: AppColors.onPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Portal del paciente',
                      style: TextStyle(
                        color: AppColors.onBrand,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: wide ? 64 : 28),
          if (wide) ...[
            const Text(
              'ESPACIO DEL PACIENTE',
              style: TextStyle(
                color: AppColors.focusRing,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Conectamos cada etapa del cuidado.',
              style: TextStyle(
                color: AppColors.onPrimary,
                fontSize: 40,
                fontWeight: FontWeight.w700,
                height: 1.2,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Reserva tus citas, consulta tus resultados y da seguimiento a tus tratamientos desde un mismo lugar.',
              style: TextStyle(
                color: AppColors.onBrand,
                fontSize: 16,
                height: 1.8,
              ),
            ),
            const SizedBox(height: 30),
            for (final item in const [
              (
                Icons.event_available_outlined,
                'Atención organizada',
                'Agenda y solicitudes de exámenes.',
              ),
              (
                Icons.science_outlined,
                'Información clínica',
                'Resultados y seguimiento de tu salud.',
              ),
              (
                Icons.medication_outlined,
                'Tu información en un solo lugar',
                'Citas, resultados y tratamientos.',
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: AppColors.onPrimary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(item.$1, color: AppColors.focusRing, size: 23),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$2,
                            style: const TextStyle(
                              color: AppColors.onPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.$3,
                            style: const TextStyle(
                              color: AppColors.onBrand,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ] else
            Text(
              'Portal del paciente',
              style: TextStyle(
                color: AppColors.onPrimary,
                fontSize: 30,
                fontWeight: FontWeight.w700,
                height: 1.12,
                letterSpacing: -1,
              ),
            ),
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
            const Text(
              'BIENVENIDO DE NUEVO',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.7,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Inicia sesión',
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(fontSize: wide ? 36 : 30, letterSpacing: -0.7),
            ),
            const SizedBox(height: 8),
            Text(
              'Ingresa tus credenciales para acceder a tu espacio de salud.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.loginDescription,
                    fontSize: 15,
                  ),
            ),
            const SizedBox(height: 28),
            Text(
              'Correo electrónico',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _email,
              inputFormatters: [sinEmojisInputFormatter],
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                hintText: 'nombre@bioandes.test',
                counterText: '',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                prefixIcon: Icon(Icons.alternate_email),
              ),
              maxLength: 150,
              validator: validarEmail,
            ),
            const SizedBox(height: 8),
            Text(
              'Utiliza el correo registrado en tu cuenta.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            Text(
              'Contraseña',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _pwd,
              inputFormatters: [sinEmojisInputFormatter],
              obscureText: !_ver,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                hintText: 'Ingresa tu contraseña',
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
            const SizedBox(height: 8),
            Text(
              'Ingresa la contraseña asociada a tu cuenta.',
              style: Theme.of(context).textTheme.bodySmall,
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
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(textoBoton),
                        const SizedBox(width: 12),
                        const Icon(Icons.arrow_forward, size: 20),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 12),
                  child: MigasPan(items: migasDeRuta('/login', 'Iniciar sesión')),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(wide ? 28 : 16),
                  child: ColoredBox(
                    color: AppColors.surface,
                    child: wide
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: identity),
                                Expanded(child: form),
                              ],
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [identity, form],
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
