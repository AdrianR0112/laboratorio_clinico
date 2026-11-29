import 'package:flutter/services.dart';

class SinEmojisInputFormatter extends TextInputFormatter {
  const SinEmojisInputFormatter();

  static const _emojiAdicionales = {
    0x00A9,
    0x00AE,
    0x203C,
    0x2049,
    0x2122,
    0x2139,
    0x231A,
    0x231B,
    0x2328,
    0x23CF,
    0x23E9,
    0x23EA,
    0x23EB,
    0x23EC,
    0x23ED,
    0x23EE,
    0x23EF,
    0x23F0,
    0x23F1,
    0x23F2,
    0x23F3,
    0x23F8,
    0x23F9,
    0x23FA,
    0x24C2,
    0x25AA,
    0x25AB,
    0x25B6,
    0x25C0,
    0x25FB,
    0x25FC,
    0x25FD,
    0x25FE,
    0x2934,
    0x2935,
    0x2B05,
    0x2B06,
    0x2B07,
    0x2B1B,
    0x2B1C,
    0x2B50,
    0x2B55,
    0x3030,
    0x303D,
    0x3297,
    0x3299,
  };

  static bool _esEmoji(int rune) =>
      (rune >= 0x1F000 && rune <= 0x1FAFF) ||
      (rune >= 0x2600 && rune <= 0x27BF) ||
      (rune >= 0xE0020 && rune <= 0xE007F) ||
      rune == 0x200D ||
      rune == 0x20E3 ||
      rune == 0xFE0F ||
      _emojiAdicionales.contains(rune);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final filtered = String.fromCharCodes(
      newValue.text.runes.where((rune) => !_esEmoji(rune)),
    );
    if (filtered == newValue.text) return newValue;

    int adjustOffset(int offset) {
      if (offset < 0) return offset;
      var sourceOffset = 0;
      var targetOffset = 0;
      for (final rune in newValue.text.runes) {
        final runeLength = rune > 0xFFFF ? 2 : 1;
        if (sourceOffset >= offset) break;
        final consumed = (offset - sourceOffset).clamp(0, runeLength).toInt();
        if (!_esEmoji(rune)) targetOffset += consumed;
        sourceOffset += runeLength;
        if (consumed < runeLength) break;
      }
      return targetOffset;
    }

    return newValue.copyWith(
      text: filtered,
      selection: TextSelection(
        baseOffset: adjustOffset(newValue.selection.baseOffset),
        extentOffset: adjustOffset(newValue.selection.extentOffset),
        affinity: newValue.selection.affinity,
        isDirectional: newValue.selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }
}

const sinEmojisInputFormatter = SinEmojisInputFormatter();

final _patronNombre = RegExp(
  r"^[A-Za-zÀ-ÖØ-öø-ÿ\u0300-\u036f]+(?:[ '-][A-Za-zÀ-ÖØ-öø-ÿ\u0300-\u036f]+)*$",
);

String? validarNombre(
  String? valor, {
  required String etiqueta,
  required int maximo,
}) {
  final texto = (valor ?? '').trim();
  if (texto.isEmpty) return '$etiqueta es obligatorio';
  if (texto.length > maximo) return 'Máximo $maximo caracteres';
  if (!_patronNombre.hasMatch(texto)) {
    return '$etiqueta solo puede contener letras, espacios, apóstrofes o guiones';
  }
  return null;
}

String? validarNombreOpcional(String? valor, {required int maximo}) {
  final texto = (valor ?? '').trim();
  if (texto.isEmpty) return null;
  if (texto.length > maximo) return 'Máximo $maximo caracteres';
  if (!_patronNombre.hasMatch(texto)) {
    return 'Use solo letras, espacios, apóstrofes o guiones';
  }
  return null;
}

String? validarTextoRequerido(
  String? valor, {
  required String etiqueta,
  required int maximo,
}) {
  final texto = (valor ?? '').trim();
  if (texto.isEmpty) return '$etiqueta es obligatorio';
  if (texto.length > maximo) return 'Máximo $maximo caracteres';
  return null;
}

String? validarTextoOpcional(String? valor, {required int maximo}) {
  if ((valor ?? '').length > maximo) return 'Máximo $maximo caracteres';
  return null;
}

String? validarEmail(String? valor) {
  final email = (valor ?? '').trim();
  if (email.isEmpty) return 'Ingrese un correo electrónico';
  if (email.length > 150) return 'Máximo 150 caracteres';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
    return 'Ingrese un correo válido';
  }
  return null;
}

String? validarCedula(String? valor) {
  if (!RegExp(r'^[0-9]{10}$').hasMatch(valor ?? '')) {
    return 'Ingrese los 10 dígitos de su cédula';
  }
  return null;
}

String? validarTelefono(String? valor) {
  final telefono = (valor ?? '').trim();
  if (telefono.isEmpty) return null;
  if (!RegExp(r'^0\d{8,9}$').hasMatch(telefono)) {
    return 'Use el formato 0991234567';
  }
  return null;
}

String? validarPassword(String? valor) {
  if (valor == null || valor.isEmpty) return 'Ingrese una contraseña';
  if (valor.length < 8 || valor.length > 128) {
    return 'Use entre 8 y 128 caracteres';
  }
  if (!RegExp(r'[A-Z]').hasMatch(valor) ||
      !RegExp(r'[a-z]').hasMatch(valor) ||
      !RegExp(r'\d').hasMatch(valor)) {
    return 'Debe tener mayúsculas, minúsculas y números';
  }
  return null;
}
