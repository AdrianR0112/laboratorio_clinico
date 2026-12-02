import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:laboratorio_app/core/ui.dart';
import 'package:laboratorio_app/features/auth/login_page.dart';
import 'package:laboratorio_app/features/auth/registro_page.dart';
import 'package:laboratorio_app/theme/app_theme.dart';

void main() {
  for (final width in [360.0, 768.0, 1440.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('Presentación $width px, texto $scale', (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Future<void> show(Widget page) async {
          await tester.pumpWidget(MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: page,
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await show(const LoginPage());
        if (width >= 1000) {
          expect(find.text('Conectamos cada etapa del cuidado.'), findsOneWidget);
        }
        expect(find.text('Inicia sesión'), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
        expect(find.textContaining('¿Es personal del laboratorio?'), findsOneWidget);
        await show(const RegistroPage());
        await tester.ensureVisible(find.widgetWithText(FilledButton, 'Crear cuenta'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        var taps = 0;
        await show(Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [
          Seccion(titulo: 'Resultado de laboratorio', accion: const EstadoChip('PENDIENTE_PAGO'), child: Column(children: [
            const Dato('Médico solicitante', 'Nombre largo para verificar la distribución adaptable'),
            FichaClinica(
              title: const Text('Examen con nombre extenso para comprobar varias líneas'),
              subtitle: const Text('Solicitud · 28/11/2026'),
              leading: const Icon(Icons.science_outlined),
              trailing: const Row(mainAxisSize: MainAxisSize.min, children: [EstadoChip('PUBLICADO'), Icon(Icons.chevron_right)]),
              onTap: () => taps++,
            ),
          ])),
        ])));
        await tester.tap(find.text('Examen con nombre extenso para comprobar varias líneas'));
        expect(taps, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
