// These URLs mirror paytr_gateway.php and paytr_callback.php.
const String kPaymentReturnPath = String.fromEnvironment(
    'USTANOMI_PAYMENT_RETURN_PATH',
    defaultValue: '/payment/return');
const String kPaymentPublicBase =
    String.fromEnvironment('USTANOMI_PUBLIC_BASE_URL');

Uri? _https(Object? value, {bool allowFragment = false}) {
  if (value is! String ||
      !RegExp(r'^https://[a-z0-9.-]+(?::443)?(?:/|\?|$)', caseSensitive: false)
          .hasMatch(value) ||
      RegExp(allowFragment ? r'[\x00-\x20\x7f\\]' : r'[\x00-\x20\x7f\\#]')
          .hasMatch(value)) {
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
  final raw = value.split('#').first.split('?').first;
  final slash = raw.indexOf('/', 8);
  if ((slash < 0 ? '' : raw.substring(slash)) != uri.path) return null;
  return uri;
}

bool _isPublicHost(String host) {
  final String lower = host.toLowerCase();
  if (lower == 'localhost' ||
      lower.endsWith('.localhost') ||
      lower.endsWith('.local') ||
      lower.endsWith('.internal')) {
    return false;
  }
  if (lower.contains(':') || lower.startsWith('[') || lower.endsWith(']')) {
    return false;
  }
  if (RegExp(r'^\d+(?:\.\d+){1,3}$').hasMatch(lower)) {
    return false;
  }
  return lower.contains('.') && !lower.endsWith('.');
}

bool isPaymentStartUrl(Object? value) {
  final uri = _https(value);
  return uri != null &&
      uri.host == 'www.paytr.com' &&
      !uri.hasQuery &&
      RegExp(r'^/odeme/guvenli/(?:[A-Za-z0-9_~-]|%2B|%2F|%3D)+$')
          .hasMatch(uri.path);
}

/// Main-frame navigation inside the 3DS WebView: PayTR hands off to the
/// issuing bank's ACS domain over public HTTPS before redirecting back.
bool isPaymentNavigationUrl(String url) {
  final uri = _https(url, allowFragment: true);
  return uri != null && _isPublicHost(uri.host);
}

/// Public HTTPS origin returned by checkout (`returnBaseUrl`) for matching 3DS redirects.
bool isPaymentReturnBase(Object? value) {
  final uri = _https(value);
  return uri != null &&
      _isPublicHost(uri.host) &&
      !uri.hasQuery &&
      !uri.hasFragment;
}

bool _matchesReturnBase(Uri target, String baseUrl) {
  final base = _https(baseUrl);
  return base != null &&
      !base.hasQuery &&
      target.origin == base.origin &&
      target.path ==
          base.path.replaceFirst(RegExp(r'/$'), '') + kPaymentReturnPath;
}

bool isPaymentReturnUrl(String url, String apiBase, {String? publicBase}) {
  final target = _https(url);
  if (target == null ||
      paymentReturnResult(url) == PaymentReturnResult.unknown) {
    return false;
  }
  return _matchesReturnBase(target, apiBase) ||
      (publicBase != null &&
          publicBase.isNotEmpty &&
          _matchesReturnBase(target, publicBase));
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
