import 'api_client.dart';

/// Riverpod's default retries a failed provider up to 10 times with backoff —
/// also for 401/403/404, which never change on their own. Only transient
/// failures (network, 5xx) are retried, and only twice.
Duration? apiRetry(int retryCount, Object error) {
  if (error is ApiException) {
    final int? code = error.statusCode;
    if (code != null && code >= 400 && code < 500) return null;
  }
  if (retryCount >= 2) return null;
  return Duration(seconds: 2 << retryCount); // 2 s, 4 s
}
