import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:convert';

import '../session/session_store.dart';
import 'session_interceptor.dart';
import 'media_auth.dart';
import 'html_unescape.dart';

/// Base URL comes from `--dart-define=USTANOMI_API_BASE=...`; empty means offline demo mode.
const String kApiBase = String.fromEnvironment('USTANOMI_API_BASE');

/// Backend `errorCode` for an account an admin suspended (403, session gone).
const String kErrorAccountSuspended = 'ACCOUNT_SUSPENDED';

/// Backend `errorCode`s for OTP send/verify limits (api/send_otp.php,
/// api/verify_otp.php): too many codes requested for this phone, or too many
/// wrong attempts on the pending code. Both point the user to support.
const String kErrorOtpPhoneLocked = 'OTP_PHONE_LOCKED';
const String kErrorOtpLocked = 'OTP_LOCKED';

/// What a screen shows for any failure: the server's own sentence for an
/// [ApiException], a calm generic line for everything else (never a raw
/// `ApiException(403, …)` or a stack-trace string).
String userMessage(Object? error) => error is ApiException
    ? error.message
    : 'Bir sorun oluştu. Lütfen tekrar deneyin.';

/// A dead server session: the server said 401 to a request that carried a
/// session cookie, so that cookie is worthless now.
const Set<String> kSessionGoneCodes = <String>{
  'UNAUTHORIZED',
  'ACCOUNT_INACTIVE'
};

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.errorCode});
  final String message;
  final int? statusCode;

  /// Machine-readable code from the envelope (`errorCode`, `error` or `code`).
  final String? errorCode;

  bool get isAccountSuspended => errorCode == kErrorAccountSuspended;

  /// True once the OTP flow should offer "Destek" instead of another retry.
  bool get isOtpLocked =>
      errorCode == kErrorOtpPhoneLocked || errorCode == kErrorOtpLocked;

  @override
  String toString() => 'ApiException($statusCode, $errorCode): $message';
}

/// Thin wrapper over Dio that unwraps the backend envelope
/// `{status, code, message, data, meta}` (also accepts legacy `{status: "ok", ...}`).
class ApiClient {
  ApiClient(this._dio, {SessionInterceptor? session, SessionStore? store})
      : _session = session ?? SessionInterceptor(),
        _store = store {
    _dio.interceptors.add(_session);
    _session.onChanged = _persist;
    MediaAuth.update(_session.cookies);
  }

  static const String _kCookies = 'session.cookies';
  static const String _kCsrf = 'session.csrf';

  final Dio _dio;
  final SessionInterceptor _session;
  final SessionStore? _store;

  bool get isConfigured => _dio.options.baseUrl.isNotEmpty;

  /// Fired once per failed call whose envelope says `ACCOUNT_SUSPENDED`, after
  /// the local session is dropped and before the error reaches the caller.
  /// The auth controller signs the user out and shows `/suspended`.
  void Function(ApiException error)? onAccountSuspended;

  /// Fired once when a request with a session cookie comes back 401
  /// (`UNAUTHORIZED` / `ACCOUNT_INACTIVE`): the server session is gone, the
  /// local one has already been dropped. The auth controller signs the
  /// user out locally and tells them to sign in again.
  void Function(ApiException error)? onSessionExpired;

  /// True once a cookie jar exists (restored or received).
  bool get hasSession => _session.hasSession;

  /// The current cookie jar / CSRF token, saved per account for switching.
  Map<String, String> get sessionCookies => _session.cookies;
  String? get csrfToken => _session.csrfToken;

  /// Puts another account's saved session in place (and persists it).
  Future<void> useSession(
      Map<String, String> cookies, String? csrfToken) async {
    _session.restore(cookies, csrfToken);
    _persist();
  }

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
      MediaAuth.update(_session.cookies);
    } on Object {
      await st.delete(_kCookies);
    }
  }

  void _persist() {
    MediaAuth.update(_session.cookies);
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
  Future<Object?> post(String path, Map<String, Object?> body) =>
      _withCsrf(() => _send(() => _dio.post<Object?>(path, data: body)));

  /// Runs a state-changing call with a CSRF token. When the server answers
  /// 403 CSRF_VALIDATION_FAILED the PHP session (and so its token) was
  /// renewed behind our back; fetch a fresh token and retry exactly once —
  /// before, every write failed until the app was restarted.
  Future<Object?> _withCsrf(Future<Object?> Function() call) async {
    if (_session.csrfToken == null) {
      await get(_session.csrfPath);
    }
    try {
      return await call();
    } on ApiException catch (e) {
      if (e.statusCode != 403 || e.errorCode != 'CSRF_VALIDATION_FAILED') {
        rethrow;
      }
      _session.forgetCsrf();
      await get(_session.csrfPath);
      return call();
    }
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
  }) {
    // A FormData can be sent once; build it per attempt (CSRF retry).
    Future<FormData> form() async => FormData.fromMap(<String, Object?>{
          ...fields,
          fileField: await MultipartFile.fromFile(filePath),
          for (final MapEntry<String, String> e in extraFiles.entries)
            e.key: await MultipartFile.fromFile(e.value),
        });
    return _withCsrf(() => _send(() async => _dio.post<Object?>(
          path,
          data: await form(),
          cancelToken: cancelToken,
          options: Options(sendTimeout: const Duration(minutes: 10)),
          onSendProgress: (int sent, int total) {
            if (total > 0) onProgress?.call(sent / total);
          },
        )));
  }

  void resetSession() {
    _session.clear();
    MediaAuth.update(const <String, String>{});
  }

  Future<Object?> _send(Future<Response<Object?>> Function() call) async {
    try {
      final Response<Object?> res = await call();
      return unwrapEnvelope(res.data, res.statusCode);
    } on DioException catch (e) {
      final Object? body = e.response?.data;
      throw _notify(ApiException(
          _messageOf(body) ?? networkErrorMessage(e.type),
          statusCode: e.response?.statusCode,
          errorCode: _codeOf(body)));
    } on ApiException catch (e) {
      throw _notify(e);
    }
  }

  /// The server already destroyed the session; forget the cookie here too so
  /// the next request does not carry a dead one, then tell the listener.
  ApiException _notify(ApiException e) {
    if (e.isAccountSuspended) {
      _session.clear();
      onAccountSuspended?.call(e);
    } else if (e.statusCode == 401 &&
        kSessionGoneCodes.contains(e.errorCode) &&
        _session.hasSession) {
      _session.clear();
      onSessionExpired?.call(e);
    }
    return e;
  }

  /// Transport failures told apart: no network vs. a server that is up but
  /// slow (the old single text blamed the user's internet for both).
  static String networkErrorMessage(DioExceptionType type) => switch (type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          'Sunucu yanıt vermedi (zaman aşımı). Lütfen tekrar deneyin.',
        DioExceptionType.connectionError =>
          'İnternet bağlantısı yok gibi görünüyor. Bağlantını kontrol edip tekrar dene.',
        DioExceptionType.cancel => 'İşlem iptal edildi.',
        _ => 'Bağlantı kurulamadı. İnternetinizi kontrol edin.',
      };

  static String? _messageOf(Object? body) {
    if (body is! Map) return null;
    final Object? m = body['message'] ?? body['error'];
    return m is String && m.isNotEmpty ? htmlUnescape(m) : null;
  }

  static String? _codeOf(Object? body) {
    if (body is! Map) return null;
    final Object? c = body['errorCode'] ?? body['error'] ?? body['code'];
    return c is String && c.isNotEmpty ? c : null;
  }

  /// The server HTML-escapes every text it returns (`e()` → `&#039;`, `&amp;`);
  /// the app renders plain text, so every string is decoded once here.
  static Object? unwrapEnvelope(Object? rawBody, int? statusCode) {
    final Object? body = htmlUnescapeDeep(rawBody);
    if (body is! Map) return body;
    if (body['status'] == 'error' || body['success'] == false) {
      throw ApiException(_messageOf(body) ?? 'Sunucu hatası',
          statusCode: statusCode, errorCode: _codeOf(body));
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
