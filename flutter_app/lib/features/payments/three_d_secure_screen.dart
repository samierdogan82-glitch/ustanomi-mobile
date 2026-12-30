import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/network/api_client.dart';
import 'payment_return.dart';

/// 3DS checkout step: pushed when the server answers checkout with
/// `requiresAction: true` (PayTR hosted page). Loads [paymentUrl]; once the
/// provider redirects back to our own site (isPaymentReturnUrl), pops with
/// the [PaymentReturnResult] read from that URL. Closing the screen pops
/// null. Escrow confirmation itself happens server-side
/// (api/payment_webhook_paytr.php) — this screen only shows the provider's
/// page.
class ThreeDSecureScreen extends StatefulWidget {
  const ThreeDSecureScreen(
      {super.key, required this.paymentUrl, this.returnBaseUrl});

  final String paymentUrl;
  final String? returnBaseUrl;

  @override
  State<ThreeDSecureScreen> createState() => _ThreeDSecureScreenState();
}

class _ThreeDSecureScreenState extends State<ThreeDSecureScreen> {
  WebViewController? _controller;
  bool _blocked = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    if (!isPaymentStartUrl(widget.paymentUrl)) {
      _blocked = true;
      return;
    }
    try {
      final controller = WebViewController();
      await controller.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          if (!mounted || _finished || _blocked) {
            return NavigationDecision.prevent;
          }
          if (request.isMainFrame &&
              isPaymentReturnUrl(request.url, kApiBase,
                  publicBase: widget.returnBaseUrl ?? kPaymentPublicBase)) {
            _finished = true;
            if (ModalRoute.of(context)?.isCurrent == true) {
              Navigator.of(context).pop(paymentReturnResult(request.url));
            }
            return NavigationDecision.prevent;
          }
          if (isPaymentNavigationUrl(request.url)) {
            return NavigationDecision.navigate;
          }
          if (request.isMainFrame) setState(() => _blocked = true);
          return NavigationDecision.prevent;
        },
      ));
      // PayTR requires JavaScript. Install the navigation policy before loading.
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      if (!mounted) return;
      setState(() => _controller = controller);
      await controller.loadRequest(Uri.parse(widget.paymentUrl));
    } catch (_) {
      if (mounted && !_finished) setState(() => _blocked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ödeme doğrulama')),
      body: _blocked
          ? const Center(child: Text('Güvenli ödeme sayfası açılamadı.'))
          : _controller == null
              ? const Center(child: CircularProgressIndicator())
              : WebViewWidget(controller: _controller!),
    );
  }
}
