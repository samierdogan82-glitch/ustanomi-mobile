/// Pure helper for [ThreeDSecureScreen]'s navigation delegate: whether a URL
/// the webview is about to load is the provider's return to our own site
/// (api_base + USTANOMI_PAYMENT_RETURN_PATH) rather than the 3DS page
/// itself. Kept provider-agnostic — the exact return URL shape depends on
/// whichever payment provider is chosen later (docs/ROADMAP.md:727).
const String kPaymentReturnPath = String.fromEnvironment(
    'USTANOMI_PAYMENT_RETURN_PATH',
    defaultValue: '/payment/return');

bool isPaymentReturnUrl(String url, String apiBase) {
  if (apiBase.isEmpty) return false;
  return url.startsWith(apiBase + kPaymentReturnPath);
}

/// What the provider's return URL says happened. Display only: the server
/// callback (api/payment_webhook_paytr.php) decides whether money is held.
enum PaymentReturnResult { ok, fail, unknown }

/// Reads `?result=ok|fail` from the return URL the server gave the provider
/// (includes/payments/paytr_callback.php paytr_return_urls()).
PaymentReturnResult paymentReturnResult(String url) {
  final String? result = Uri.tryParse(url)?.queryParameters['result'];
  return switch (result) {
    'ok' => PaymentReturnResult.ok,
    'fail' => PaymentReturnResult.fail,
    _ => PaymentReturnResult.unknown,
  };
}

/// Snackbar text after the 3DS screen closes. [result] is null when the
/// user closed it; PayTR then reports failure after its 30 min timeout and
/// the server reopens the lead.
String paymentReturnMessage(PaymentReturnResult? result) => switch (result) {
      PaymentReturnResult.ok =>
        'Ödemeniz alındı, doğrulanıyor. Onaylanınca İşlerim\'de görünür.',
      PaymentReturnResult.fail =>
        'Ödeme tamamlanmadı. Teklifler yeniden açılacak, tekrar seçebilirsiniz.',
      _ =>
        'Ödeme yarıda kaldı. 30 dakika içinde tamamlanmazsa teklifler yeniden açılır.',
    };
