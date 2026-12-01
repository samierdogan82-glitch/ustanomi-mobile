import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/network/api_client.dart';
import 'payment_return.dart';

/// 3DS checkout step (docs/ROADMAP.md:726-727): pushed only when the server
/// answers checkout with `requiresAction: true` (never with FakeGateway, so
/// this never shows today). Loads [paymentUrl]; once the provider redirects
/// back to our own site (isPaymentReturnUrl), pops with `true` so the caller
/// can send the user to `/jobs`. Escrow confirmation itself happens
/// server-side (api/payment_webhook.php) — this screen only shows the
/// provider's page.
class ThreeDSecureScreen extends StatefulWidget {
  const ThreeDSecureScreen({super.key, required this.paymentUrl});

  final String paymentUrl;

  @override
  State<ThreeDSecureScreen> createState() => _ThreeDSecureScreenState();
}

class _ThreeDSecureScreenState extends State<ThreeDSecureScreen> {
  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (NavigationRequest request) {
        if (isPaymentReturnUrl(request.url, kApiBase)) {
          Navigator.of(context).pop(true);
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      },
    ))
    ..loadRequest(Uri.parse(widget.paymentUrl));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ödeme doğrulama')),
      body: WebViewWidget(controller: _controller),
    );
  }
}
