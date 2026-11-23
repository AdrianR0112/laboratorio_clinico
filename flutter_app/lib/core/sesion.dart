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
  int? get pacienteId => usuario?['paciente_id'] as int?;
  int? get medicoId => usuario?['medico_id'] as int?;
  int? get laboratoristaId => usuario?['laboratorista_id'] as int?;
  String get nombre => (usuario?['nombre'] as String?) ?? (usuario?['email'] as String? ?? '');

  /// Rol con el que se usa la app (la app es para paciente, médico y laboratorista).
  String? get rolPrincipal {
    if (medicoId != null && tieneRol('MEDICO')) return 'MEDICO';
    if (laboratoristaId != null && tieneRol('LABORATORISTA')) return 'LABORATORISTA';
    if (pacienteId != null && tieneRol('PACIENTE')) return 'PACIENTE';
    return null;
  }

  String get rutaInicio => switch (rolPrincipal) {
        'MEDICO' => '/medico',
        'LABORATORISTA' => '/laboratorista',
        'PACIENTE' => '/paciente',
        _ => '/sin-acceso',
      };

  Future<void> cargar() async {
    final p = await SharedPreferences.getInstance();
    final datos = p.getString('sesion');
    if (datos != null) {
      final m = jsonDecode(datos) as Map<String, dynamic>;
      accessToken = m['access'];
      refreshToken = m['refresh'];
      usuario = (m['usuario'] as Map?)?.cast<String, dynamic>();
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
