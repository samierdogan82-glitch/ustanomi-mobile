// These URLs mirror paytr_gateway.php and paytr_callback.php.
const String kPaymentReturnPath = String.fromEnvironment(
    'USTANOMI_PAYMENT_RETURN_PATH',
    defaultValue: '/payment/return');

Uri? _https(Object? value) {
  if (value is! String ||
      !RegExp(r'^https://[a-z0-9.-]+(?::443)?(?:/|$)', caseSensitive: false)
          .hasMatch(value) ||
      RegExp(r'[\x00-\x20\x7f\\#]').hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443 ||
      uri.scheme != 'https') {
    return null;
  }
  // Reject paths a URI parser would normalize into an allowed path.
  final raw = value.split('?').first;
  final slash = raw.indexOf('/', 8);
  if ((slash < 0 ? '' : raw.substring(slash)) != uri.path) return null;
  return uri;
}

bool isPaymentStartUrl(Object? value) {
  final uri = _https(value);
  return uri != null &&
      uri.host == 'www.paytr.com' &&
      !uri.hasQuery &&
      RegExp(r'^/odeme/guvenli/(?:[A-Za-z0-9_~-]|%2B|%2F|%3D)+$')
          .hasMatch(uri.path);
}

bool isPaymentNavigationUrl(String url) => _https(url)?.host == 'www.paytr.com';

bool isPaymentReturnUrl(String url, String apiBase) {
  final base = _https(apiBase);
  final target = _https(url);
  return base != null &&
      !base.hasQuery &&
      target != null &&
      target.origin == base.origin &&
      target.path ==
          base.path.replaceFirst(RegExp(r'/$'), '') + kPaymentReturnPath &&
      paymentReturnResult(url) != PaymentReturnResult.unknown;
}

/// Display only. The verified server callback decides payment status.
enum PaymentReturnResult { ok, fail, unknown }

PaymentReturnResult paymentReturnResult(String url) =>
    switch (_https(url)?.query) {
      'result=ok' => PaymentReturnResult.ok,
      'result=fail' => PaymentReturnResult.fail,
      _ => PaymentReturnResult.unknown,
    };

/// Snackbar text after the 3DS screen closes. [result] is null when the
/// user closed it; PayTR then reports failure after its 30 min timeout and
/// the server reopens the lead.
String paymentReturnMessage(PaymentReturnResult? result) => switch (result) {
      PaymentReturnResult.ok =>
        'Ödeme durumu doğrulanıyor. Onaylanınca İşlerim\'de görünür.',
      PaymentReturnResult.fail =>
        'Ödeme tamamlanmadı. Teklifler yeniden açılacak, tekrar seçebilirsiniz.',
      _ =>
        'Ödeme yarıda kaldı. 30 dakika içinde tamamlanmazsa teklifler yeniden açılır.',
    };
