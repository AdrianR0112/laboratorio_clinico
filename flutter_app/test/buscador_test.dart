import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:laboratorio_app/core/ui.dart';

void main() {
  testWidgets('el buscador informa cambios y permite limpiar el texto', (
    tester,
  ) async {
    var valor = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CampoBusqueda(
            valor: valor,
            onChanged: (v) => valor = v,
            hintText: 'Buscar citas',
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'cita');
    await tester.pump();
    expect(valor, 'cita');
    await tester.tap(find.byTooltip('Limpiar búsqueda'));
    await tester.pump();

    expect(valor, isEmpty);
    expect(find.text('cita'), findsNothing);
  });
}
