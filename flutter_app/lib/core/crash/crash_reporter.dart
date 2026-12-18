import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../network/api_client.dart';

/// Build label sent with every report: `--dart-define=APP_BUILD=1.4.0+12`.
const String kAppBuild =
    String.fromEnvironment('APP_BUILD', defaultValue: 'dev');

/// Sends one report body to the server; may throw (the reporter catches).
typedef CrashSend = Future<void> Function(Map<String, Object?> body);

/// Reports uncaught errors to `api/client_log.php` (dependency-free baseline;
/// Sentry can later be added on the same hooks). Never throws, never blocks
/// the UI, and does not resend the same error within [dedupeWindow] or more
/// than [maxPerRun] reports per app run, so a crash loop cannot flood the
/// server (which also rate-limits and groups by fingerprint).
class CrashReporter {
  CrashReporter({
    required CrashSend send,
    this.enabled = true,
    this.dedupeWindow = const Duration(minutes: 10),
    this.maxPerRun = 20,
    DateTime Function()? now,
    String? platform,
  })  : _send = send,
        _now = now ?? DateTime.now,
        _platform =
            platform ?? crashPlatformName(defaultTargetPlatform, isWeb: kIsWeb);

  final CrashSend _send;
  final bool enabled;
  final Duration dedupeWindow;
  final int maxPerRun;
  final DateTime Function() _now;
  final String _platform;
  final Map<String, DateTime> _lastSent = <String, DateTime>{};
  int _sent = 0;

  /// Builds the request body (pure; the server scrubs personal data again).
  Map<String, Object?> payload(String kind, Object error, StackTrace? stack) {
    // Do not serialize arbitrary error text, arguments, URLs or local paths.
    // Keep only project source locations from actual Dart frames.
    final RegExp frame = RegExp(
      r'^#\d+\s+[^\n]*?\(package:ustanomi_flutter/([a-zA-Z0-9_/]+\.dart:\d{1,5}:\d{1,5})\)$',
      multiLine: true,
    );
    final String locations = frame
        .allMatches(stack?.toString() ?? '')
        .take(20)
        .map((m) => m[1]!)
        .join('\n');
    return <String, Object?>{
      'kind': kind,
      'message': _cap(error.runtimeType.toString(), 500),
      'stack': _cap(locations, 3000),
      'appVersion': kAppBuild,
      'platform': _platform,
    };
  }

  /// Fire-and-forget; resolves once sent, skipped or failed.
  Future<void> report(String kind, Object error, StackTrace? stack) async {
    if (!enabled || _sent >= maxPerRun) return;
    final Map<String, Object?> body = payload(kind, error, stack);
    final String key = '$kind|${body['message']}|'
        '${(body['stack']! as String).split('\n').first}';
    final DateTime now = _now();
    final DateTime? last = _lastSent[key];
    if (last != null && now.difference(last) < dedupeWindow) return;
    _lastSent[key] = now;
    _sent++;
    try {
      await _send(body).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Reporting must never cause another error.
    }
  }

  static String _cap(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}

/// Server-side platform values (includes/crash-reports.php CRASH_PLATFORMS).
String crashPlatformName(TargetPlatform p, {bool isWeb = false}) {
  if (isWeb) return 'web';
  return switch (p) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    _ => 'other',
  };
}

/// Sender over a bare Dio (no session interceptor, so a failing request can
/// never re-enter error handling). No-op in offline demo mode.
CrashSend httpCrashSend({String apiBase = kApiBase}) {
  if (apiBase.isEmpty) return (Map<String, Object?> _) async {};
  final Dio dio = Dio(BaseOptions(
    baseUrl: apiBase,
    connectTimeout: const Duration(seconds: 5),
    sendTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 5),
    headers: <String, String>{'Accept': 'application/json'},
  ));
  return (Map<String, Object?> body) async {
    await dio.post<Object?>('/api/client_log.php', data: body);
  };
}

/// Hooks Flutter framework errors and uncaught platform/async errors into
/// [reporter]. Only local debug builds forward raw framework diagnostics.
void installCrashHandlers(CrashReporter reporter) {
  final FlutterExceptionHandler? previous = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kDebugMode) (previous ?? FlutterError.presentError)(details);
    unawaited(reporter.report('flutter', details.exception, details.stack));
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    unawaited(reporter.report('platform', error, stack));
    return true;
  };
}
