import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'core/router.dart';
import 'core/sesion.dart';
import 'core/ui.dart';
import 'theme/app_theme.dart';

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
    return MaterialApp.router(
      title: nombreApp,
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: AppTheme.light,
      builder: (context, child) =>
          CapaConexion(child: child ?? const SizedBox.shrink()),
    );
  }
}
