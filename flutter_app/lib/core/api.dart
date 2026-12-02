import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import 'sesion.dart';

typedef Json = Map<String, dynamic>;

/// Error devuelto por la API: {"status", "mensaje", "codigo", "detalle"}.
class ApiException implements Exception {
  ApiException(this.status, this.mensaje, {this.codigo, this.detalle});
  final int status;
  final String mensaje;
  final Object? codigo;
  final Object? detalle;

  bool get conflicto => status == 409;
  bool get concurrencia =>
      codigo == 50020 || codigo == 'PRECONDICION_REQUERIDA';
  bool get contingencia => status == 503;

  /// Mensaje legible incluyendo errores de validación por campo.
  String get texto {
    if (detalle is Map) {
      final campos = (detalle as Map).entries
          .map((e) {
            final v = e.value;
            return '${e.key}: ${v is List ? v.join(', ') : v}';
          })
          .join('\n');
      return '$mensaje\n$campos';
    }
    return mensaje;
  }

  @override
  String toString() => texto;
}

/// Respuesta con datos y cabeceras relevantes (ETag para control optimista).
class Respuesta<T> {
  Respuesta(this.datos, this.etag, this.origen);
  final T datos;
  final String? etag;
  final String origen;
}

/// Cliente HTTP de la API: JWT, refresh automático, ETag/If-Match, Idempotency-Key, contingencia.
class Api {
  Api._() {
    _dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onRequest: (o, h) {
          final t = Sesion.instancia.accessToken;
          if (t != null && !o.headers.containsKey('Authorization')) {
            o.headers['Authorization'] = 'Bearer $t';
          }
          o.headers['X-Request-ID'] = _uuid.v4().replaceAll('-', '');
          h.next(o);
        },
        onResponse: (r, h) {
          sinConexion.value = false;
          if (!r.requestOptions.path.startsWith('/health')) {
            modoContingencia.value =
                r.headers.value('x-data-source') == 'supabase';
          }
          h.next(r);
        },
        onError: (e, h) async {
          final r = e.response;
          if (_esFalloDeConexion(e) || (r?.statusCode ?? 0) >= 500) {
            sinConexion.value = true;
          } else if (r != null) {
            sinConexion.value = false;
          }
          final ruta = e.requestOptions.path;
          final noRenovar = const {
            '/api/auth/login',
            '/api/auth/registro',
            '/api/auth/refresh',
            '/api/auth/logout',
          }.contains(ruta);
          if (r?.statusCode == 401 &&
              !noRenovar &&
              Sesion.instancia.refreshToken != null &&
              e.requestOptions.extra['reintento'] != true) {
            if (await _refrescar()) {
              final o = e.requestOptions
                ..extra['reintento'] = true
                ..headers['Authorization'] =
                    'Bearer ${Sesion.instancia.accessToken}';
              try {
                return h.resolve(await _dio.fetch(o));
              } on DioException catch (e2) {
                return h.next(e2);
              }
            }
            await Sesion.instancia.cerrar();
          }
          h.next(e);
        },
      ),
    );
  }

  static final Api i = Api._();
  static const _uuid = Uuid();
  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
      contentType: 'application/json',
    ),
  );

  /// true cuando la última respuesta vino de Supabase (Azure SQL caído).
  final ValueNotifier<bool> modoContingencia = ValueNotifier(false);
  final ValueNotifier<bool> sinConexion = ValueNotifier(false);

  String nuevaClaveIdempotencia() => _uuid.v4().replaceAll('-', '');

  bool _esFalloDeConexion(DioException e) =>
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.sendTimeout;

  Future<void> verificarConexion() async {
    await _req<Object?>('GET', '/health/ready');
  }

  Future<bool> _refrescar() async {
    try {
      final r = await Dio(BaseOptions(baseUrl: apiBaseUrl)).post(
        '/api/auth/refresh',
        options: Options(
          headers: {'Authorization': 'Bearer ${Sesion.instancia.refreshToken}'},
        ),
      );
      await Sesion.instancia.guardar((r.data as Map).cast<String, dynamic>());
      return true;
    } catch (_) {
      return false;
    }
  }

  ApiException _error(Object e) {
    if (e is DioException) {
      final d = e.response?.data;
      if (d is Map && d['mensaje'] != null) {
        return ApiException(
          e.response!.statusCode ?? 0,
          d['mensaje'].toString(),
          codigo: d['codigo'],
          detalle: d['detalle'],
        );
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        return ApiException(
          0,
          'No se pudo conectar con el servidor ($apiBaseUrl).',
        );
      }
      return ApiException(
        e.response?.statusCode ?? 0,
        'Error de comunicación (${e.response?.statusCode ?? e.type.name}).',
      );
    }
    return ApiException(0, e.toString());
  }

  Future<Respuesta<T>> _req<T>(
    String metodo,
    String ruta, {
    Object? cuerpo,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) async {
    try {
      final r = await _dio.request(
        ruta,
        data: cuerpo,
        queryParameters: query?..removeWhere((k, v) => v == null || v == ''),
        options: Options(method: metodo, headers: headers),
      );
      return Respuesta<T>(
        r.data as T,
        r.headers.value('etag'),
        r.headers.value('x-data-source') ?? 'azure',
      );
    } catch (e) {
      throw _error(e);
    }
  }

  Future<Respuesta<T>> getR<T>(String ruta, {Map<String, dynamic>? query}) =>
      _req<T>('GET', ruta, query: query);

  Future<T> get<T>(String ruta, {Map<String, dynamic>? query}) async =>
      (await getR<T>(ruta, query: query)).datos;

  Future<Respuesta<T>> postR<T>(
    String ruta, {
    Object? cuerpo,
    String? ifMatch,
    String? idempotencia,
  }) => _req<T>(
    'POST',
    ruta,
    cuerpo: cuerpo ?? {},
    headers: {'If-Match': ?ifMatch, 'Idempotency-Key': ?idempotencia},
  );

  Future<T> post<T>(
    String ruta, {
    Object? cuerpo,
    String? ifMatch,
    String? idempotencia,
  }) async => (await postR<T>(
    ruta,
    cuerpo: cuerpo,
    ifMatch: ifMatch,
    idempotencia: idempotencia,
  )).datos;

  Future<T> patch<T>(String ruta, {Object? cuerpo, String? ifMatch}) async =>
      (await _req<T>(
        'PATCH',
        ruta,
        cuerpo: cuerpo,
        headers: {'If-Match': ?ifMatch},
      )).datos;

  Future<T> put<T>(String ruta, {Object? cuerpo}) async =>
      (await _req<T>('PUT', ruta, cuerpo: cuerpo)).datos;

  Future<Uint8List> bytes(String ruta) async {
    try {
      final r = await _dio.get<List<int>>(
        ruta,
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(r.data!);
    } catch (e) {
      throw _error(e);
    }
  }

  /// Lista "items" de una respuesta paginada.
  Future<List<Json>> items(String ruta, {Map<String, dynamic>? query}) async {
    final d = await get<Map>(ruta, query: {'size': 100, ...?query});
    return ((d['items'] as List?) ?? const [])
        .cast<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();
  }

  Future<List<Json>> lista(String ruta, {Map<String, dynamic>? query}) async {
    final d = await get<List>(ruta, query: query);
    return d.cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  // --------------------------------------------------------------- autenticación
  Future<void> login(String email, String password) async {
    final r = await post<Map>(
      '/api/auth/login',
      cuerpo: {'email': email, 'password': password},
    );
    if (!Sesion.esCuentaPaciente(r['usuario'] as Map?)) {
      // Cuenta de personal: se revoca el token emitido y no se guarda la sesión
      try {
        await _dio.post(
          '/api/auth/logout',
          options: Options(
            headers: {'Authorization': 'Bearer ${r['refresh_token']}'},
          ),
        );
      } catch (_) {}
      throw ApiException(403, mensajePersonal, codigo: 'SOLO_PACIENTES');
    }
    await Sesion.instancia.guardar(r.cast<String, dynamic>());
  }

  Future<void> logout() async {
    final rt = Sesion.instancia.refreshToken;
    if (rt != null) {
      try {
        await _dio.post(
          '/api/auth/logout',
          options: Options(headers: {'Authorization': 'Bearer $rt'}),
        );
      } catch (_) {}
    }
    await Sesion.instancia.cerrar();
  }
}
