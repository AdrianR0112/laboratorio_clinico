import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laboratorio_app/validador/validadores.dart';

void main() {
  test('filtra emojis escritos o pegados y conserva el texto restante', () {
    const formatter = SinEmojisInputFormatter();
    const entrada = 'A😀B';
    final salida = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: entrada,
        selection: TextSelection.collapsed(offset: 3),
      ),
    );

    expect(salida.text, 'AB');
    expect(salida.selection.baseOffset, 1);
  });

  test('elimina secuencias emoji compuestas', () {
    const formatter = SinEmojisInputFormatter();
    const entrada = 'A👨‍👩‍👧‍👦❤️🇪🇨B';
    final salida = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: entrada,
        selection: TextSelection.collapsed(offset: entrada.length),
      ),
    );

    expect(salida.text, 'AB');
    expect(salida.selection.baseOffset, 2);
  });

  group('validarNombre', () {
    test('acepta nombres con tildes, espacios y guiones', () {
      expect(
        validarNombre('María José', etiqueta: 'El nombre', maximo: 100),
        isNull,
      );
      expect(
        validarNombre('Ana-María', etiqueta: 'El nombre', maximo: 100),
        isNull,
      );
    });

    test('rechaza números y signos en nombres', () {
      expect(
        validarNombre('Ana123', etiqueta: 'El nombre', maximo: 100),
        isNotNull,
      );
      expect(
        validarNombre('12345', etiqueta: 'El nombre', maximo: 100),
        isNotNull,
      );
    });
  });

  group('validarEmail', () {
    test('acepta correo válido con espacios alrededor', () {
      expect(validarEmail(' paciente@example.com '), isNull);
    });

    test(
      'rechaza correo vacío, mal formado o más largo que la API permite',
      () {
        expect(validarEmail(' '), isNotNull);
        expect(validarEmail('correo-invalido'), isNotNull);
        expect(validarEmail('${'a' * 140}@example.com'), isNotNull);
      },
    );
  });

  group('validarPassword', () {
    test('exige mayúscula, minúscula, número y entre 8 y 128 caracteres', () {
      expect(validarPassword('Paciente2026x'), isNull);
      expect(validarPassword('abc12345'), isNotNull);
      expect(validarPassword('A1b'), isNotNull);
      expect(validarPassword('A1${'a' * 127}'), isNotNull);
    });
  });

  test(
    'valida campos requeridos, cédula, teléfono y longitudes opcionales',
    () {
      expect(
        validarTextoRequerido('  ', etiqueta: 'El nombre', maximo: 100),
        isNotNull,
      );
      expect(
        validarTextoRequerido('Ana', etiqueta: 'El nombre', maximo: 100),
        isNull,
      );
      expect(validarCedula('1712345678'), isNull);
      expect(validarCedula('171234'), isNotNull);
      expect(validarCedula('17123A5678'), isNotNull);
      expect(validarTelefono(''), isNull);
      expect(validarTelefono('0991234567'), isNull);
      expect(validarTelefono('123'), isNotNull);
      expect(validarTextoOpcional('x' * 501, maximo: 500), isNotNull);
    },
  );
}
