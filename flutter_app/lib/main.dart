import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'core/router.dart';
import 'core/sesion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  Intl.defaultLocale = 'es';
  await Sesion.instancia.cargar();
  runApp(const LaboratorioApp());
}

class LaboratorioApp extends StatelessWidget {
  const LaboratorioApp({super.key});

  @override
  Widget build(BuildContext context) {
    const semilla = Color(0xFF1F4E79);
    return MaterialApp.router(
      title: nombreApp,
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: semilla),
        cardTheme: const CardThemeData(elevation: 0.5),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
      ),
      darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: semilla, brightness: Brightness.dark)),
    );
  }
}
