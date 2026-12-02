import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:laboratorio_app/features/paciente/dialogos.dart';
import 'package:laboratorio_app/theme/app_theme.dart';

void main() {
  testWidgets('cerrar el diálogo de cancelación de cita no deja dependencias', (
    tester,
  ) async {
    String? resultado = 'pendiente';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                resultado = await dialogoTexto(
                  context,
                  'Cancelar cita',
                  'Motivo',
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(resultado, isNull);
    expect(tester.takeException(), isNull);
  });
}
