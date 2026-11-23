import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';
import '../paciente/tratamientos_page.dart';

class TratamientosMedicoPage extends StatelessWidget {
  const TratamientosMedicoPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const Estructura(titulo: 'Tratamientos', child: ListaTratamientos(filtroEstado: true));
}
