import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:convert';

import '../session/session_store.dart';
import 'session_interceptor.dart';

/// Base URL comes from `--dart-define=USTANOMI_API_BASE=...`; empty means offline demo mode.
const String kApiBase = String.fromEnvironment('USTANOMI_API_BASE');

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Thin wrapper over Dio that unwraps the backend envelope
/// `{status, code, message, data, meta}` (also accepts legacy `{status: "ok", ...}`).
class ApiClient {
  ApiClient(this._dio, {SessionInterceptor? session, SessionStore? store})
      : _session = session ?? SessionInterceptor(),
        _store = store {
    _dio.interceptors.add(_session);
    _session.onChanged = _persist;
  }

  static const String _kCookies = 'session.cookies';
  static const String _kCsrf = 'session.csrf';

  final Dio _dio;
  final SessionInterceptor _session;
  final SessionStore? _store;

  bool get isConfigured => _dio.options.baseUrl.isNotEmpty;

  /// True once a cookie jar exists (restored or received).
  bool get hasSession => _session.hasSession;

  /// Loads the persisted cookie jar + CSRF token. Call once at startup,
  /// before the first authenticated request.
  Future<void> restoreSession() async {
    final SessionStore? st = _store;
    if (st == null) return;
    final String? raw = await st.read(_kCookies);
    if (raw == null || raw.isEmpty) return;
    try {
      final Map<String, String> cookies =
          (jsonDecode(raw) as Map<Object?, Object?>).cast<String, String>();
      _session.restore(cookies, await st.read(_kCsrf));
    } on Object {
      await st.delete(_kCookies);
    }
  }

  void _persist() {
    final SessionStore? st = _store;
    if (st == null) return;
    if (_session.cookies.isEmpty) {
      st.delete(_kCookies);
      st.delete(_kCsrf);
      return;
    }
    st.write(_kCookies, jsonEncode(_session.cookies));
    final String? csrf = _session.csrfToken;
    if (csrf != null) st.write(_kCsrf, csrf);
  }

  Future<Object?> get(String path, {Map<String, Object?>? query}) =>
      _send(() => _dio.get<Object?>(path, queryParameters: query));

  /// POST with session cookie + CSRF token (fetched once on demand).
  Future<Object?> post(String path, Map<String, Object?> body) async {
    if (_session.csrfToken == null) {
      await get(_session.csrfPath);
    }
    return _send(() => _dio.post<Object?>(path, data: body));
  }

  /// Multipart upload with progress (0..1). Long send timeout for large videos.
  Future<Object?> upload(
    String path, {
    required String fileField,
    required String filePath,
    required Map<String, Object?> fields,
    Map<String, String> extraFiles = const <String, String>{},
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (_session.csrfToken == null) {
      await get(_session.csrfPath);
    }
    final FormData form = FormData.fromMap(<String, Object?>{
      ...fields,
      fileField: await MultipartFile.fromFile(filePath),
      for (final MapEntry<String, String> e in extraFiles.entries)
        e.key: await MultipartFile.fromFile(e.value),
    });
    return _send(() => _dio.post<Object?>(
          path,
          data: form,
          cancelToken: cancelToken,
          options: Options(sendTimeout: const Duration(minutes: 10)),
          onSendProgress: (int sent, int total) {
            if (total > 0) onProgress?.call(sent / total);
          },
        ));
  }

  void resetSession() => _session.clear();

  Future<Object?> _send(Future<Response<Object?>> Function() call) async {
    try {
      final Response<Object?> res = await call();
      return unwrapEnvelope(res.data, res.statusCode);
    } on DioException catch (e) {
      final Object? body = e.response?.data;
      throw ApiException(
          _messageOf(body) ??
              'Bağlantı kurulamadı. İnternetinizi kontrol edin.',
          statusCode: e.response?.statusCode);
    }
  }

  static String? _messageOf(Object? body) {
    if (body is! Map) return null;
    final Object? m = body['message'] ?? body['error'];
    return m is String && m.isNotEmpty ? m : null;
  }

  static Object? unwrapEnvelope(Object? body, int? statusCode) {
    if (body is! Map) return body;
    if (body['status'] == 'error' || body['success'] == false) {
      throw ApiException(_messageOf(body) ?? 'Sunucu hatası',
          statusCode: statusCode);
    }
    return body.containsKey('data') ? body['data'] : body;
  }
}

final Provider<ApiClient> apiClientProvider = Provider<ApiClient>((Ref ref) {
  return ApiClient(
      store: ref.watch(sessionStoreProvider),
      Dio(BaseOptions(
        baseUrl: kApiBase,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: <String, String>{'Accept': 'application/json'},
      )));
});
