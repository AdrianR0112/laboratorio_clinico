import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:laboratorio_app/core/api.dart';
import 'package:laboratorio_app/core/ui.dart';

void main() {
  testWidgets('muestra la pantalla de conexión y la oculta al recuperarse', (
    tester,
  ) async {
    final sinConexion = Api.i.sinConexion;
    sinConexion.value = false;
    addTearDown(() => sinConexion.value = false);

    await tester.pumpWidget(
      MaterialApp(
        home: CapaConexion(
          child: const Scaffold(body: Center(child: Text('Contenido'))),
        ),
      ),
    );

    sinConexion.value = true;
    await tester.pump();
    expect(find.text('No se logró conectar'), findsOneWidget);
    expect(find.text('Contenido'), findsOneWidget);

    sinConexion.value = false;
    await tester.pump();
    expect(find.text('No se logró conectar'), findsNothing);
  });
}
