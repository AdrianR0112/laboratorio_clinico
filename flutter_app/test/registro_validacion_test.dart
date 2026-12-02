import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:laboratorio_app/features/auth/registro_page.dart';
import 'package:laboratorio_app/theme/app_theme.dart';

void main() {
  testWidgets('registro filtra letras de la cédula y números de nombres', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const RegistroPage()),
    );

    const cedula = ValueKey<String>('cedula');
    const nombres = ValueKey<String>('nombres');

    await tester.enterText(find.byKey(cedula), '17AB12345678');
    await tester.enterText(find.byKey(nombres), 'Ana123 María');

    expect(
      tester.widget<TextFormField>(find.byKey(cedula)).controller?.text,
      '1712345678',
    );
    expect(
      tester.widget<TextFormField>(find.byKey(nombres)).controller?.text,
      'Ana María',
    );
  });

  testWidgets(
    'registro informa campos requeridos y deja vacíos los opcionales',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const RegistroPage()),
      );
      final botonCrearCuenta = find.widgetWithText(FilledButton, 'Crear cuenta');
      await tester.ensureVisible(botonCrearCuenta);
      await tester.tap(botonCrearCuenta);
      await tester.pumpAndSettle();

      expect(find.text('Ingrese los 10 dígitos de su cédula'), findsOneWidget);
      expect(find.text('Seleccione la fecha de nacimiento'), findsOneWidget);
      expect(find.text('El nombre es obligatorio'), findsOneWidget);
      expect(find.text('El apellido es obligatorio'), findsOneWidget);
      expect(find.text('Seleccione una opción'), findsOneWidget);
      expect(find.text('Ingrese un correo electrónico'), findsOneWidget);
      expect(find.text('Ingrese una contraseña'), findsOneWidget);
      expect(find.text('Confirme la contraseña'), findsOneWidget);
      expect(find.text('Use el formato 0991234567'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
