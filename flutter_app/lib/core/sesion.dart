import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sesión del usuario autenticado (tokens JWT + datos del usuario emitidos por la API).
class Sesion extends ChangeNotifier {
  Sesion._();
  static final Sesion instancia = Sesion._();

  String? accessToken;
  String? refreshToken;
  Map<String, dynamic>? usuario;
  bool cargada = false;

  bool get autenticado => accessToken != null && usuario != null;
  List<String> get roles => ((usuario?['roles'] as List?) ?? const []).cast<String>();
  bool tieneRol(String r) => roles.contains(r);
  List<String> get permisos => ((usuario?['permisos'] as List?) ?? const []).cast<String>();
  int? get pacienteId => usuario?['paciente_id'] as int?;
  String get nombre => (usuario?['nombre'] as String?) ?? (usuario?['email'] as String? ?? '');

  /// El portal Flutter es exclusivo para pacientes (cuenta con rol PACIENTE y ficha de paciente).
  /// El personal (laboratoristas, médicos, administradores) usa el sistema transaccional Angular.
  static bool esCuentaPaciente(Map? u) =>
      u != null && ((u['roles'] as List?) ?? const []).contains('PACIENTE') && u['paciente_id'] != null;

  String? get rolPrincipal => esCuentaPaciente(usuario) ? 'PACIENTE' : null;

  /// Permiso asignado al rol del paciente (claim `permisos` del JWT).
  bool puede(String permiso) => permisos.contains(permiso);

  String get rutaInicio => '/paciente';

  Future<void> cargar() async {
    final p = await SharedPreferences.getInstance();
    final datos = p.getString('sesion');
    if (datos != null) {
      final m = jsonDecode(datos) as Map<String, dynamic>;
      accessToken = m['access'];
      refreshToken = m['refresh'];
      usuario = (m['usuario'] as Map?)?.cast<String, dynamic>();
      // Sesiones antiguas de personal guardadas en el navegador no se reutilizan
      if (!esCuentaPaciente(usuario)) {
        accessToken = refreshToken = null;
        usuario = null;
        await p.remove('sesion');
      }
    }
    cargada = true;
    notifyListeners();
  }

  Future<void> guardar(Map<String, dynamic> respuestaLogin) async {
    accessToken = respuestaLogin['access_token'];
    refreshToken = respuestaLogin['refresh_token'];
    usuario = (respuestaLogin['usuario'] as Map).cast<String, dynamic>();
    final p = await SharedPreferences.getInstance();
    await p.setString('sesion', jsonEncode({'access': accessToken, 'refresh': refreshToken, 'usuario': usuario}));
    notifyListeners();
  }

  Future<void> cerrar() async {
    accessToken = refreshToken = null;
    usuario = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('sesion');
    notifyListeners();
  }
}
