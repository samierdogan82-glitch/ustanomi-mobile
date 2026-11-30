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
