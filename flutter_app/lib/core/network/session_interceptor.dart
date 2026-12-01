import 'package:dio/dio.dart';

/// Keeps the PHP session cookie and CSRF token across requests, which the
/// backend requires for every state-changing call (`X-CSRF-Token` header).
class SessionInterceptor extends Interceptor {
  SessionInterceptor({this.csrfPath = '/api/csrf.php'});

  final String csrfPath;
  final Map<String, String> _cookies = <String, String>{};
  String? _csrfToken;

  /// Called whenever the cookie jar or CSRF token changes (for persistence).
  void Function()? onChanged;

  /// Puts back what was persisted (cookies as name=value map).
  void restore(Map<String, String> cookies, String? csrfToken) {
    _cookies
      ..clear()
      ..addAll(cookies);
    _csrfToken = csrfToken;
  }

  bool get hasSession => _cookies.isNotEmpty;

  String? get csrfToken => _csrfToken;
  Map<String, String> get cookies => Map<String, String>.unmodifiable(_cookies);

  void clear() {
    _cookies.clear();
    _csrfToken = null;
    onChanged?.call();
  }

  /// The server rejected the token (its session was renewed): drop it so the
  /// next POST fetches a fresh one first.
  void forgetCsrf() {
    if (_csrfToken == null) return;
    _csrfToken = null;
    onChanged?.call();
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_cookies.isNotEmpty) {
      options.headers['Cookie'] = _cookies.entries
          .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
          .join('; ');
    }
    final String? token = _csrfToken;
    if (token != null && options.method.toUpperCase() != 'GET') {
      options.headers['X-CSRF-Token'] = token;
    }
    handler.next(options);
  }

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    _capture(response);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final Response<dynamic>? r = err.response;
    if (r != null) _capture(r);
    handler.next(err);
  }

  void _capture(Response<dynamic> r) {
    final String before = '$_cookies|$_csrfToken';
    storeSetCookies(r.headers['set-cookie'] ?? const <String>[]);
    final Object? body = r.data;
    if (body is Map && body['csrf_token'] is String) {
      _csrfToken = body['csrf_token'] as String;
    }
    if ('$_cookies|$_csrfToken' != before) onChanged?.call();
  }

  /// Parses `name=value; Path=/; HttpOnly` headers; an empty value deletes the cookie.
  void storeSetCookies(List<String> headers) {
    for (final String h in headers) {
      final String pair = h.split(';').first.trim();
      final int eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final String name = pair.substring(0, eq).trim();
      final String value = pair.substring(eq + 1).trim();
      if (value.isEmpty || value == 'deleted') {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }
}
