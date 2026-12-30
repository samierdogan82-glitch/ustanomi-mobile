import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/payments/payment_return.dart';

void main() {
  group('paymentReturnResult', () {
    const String base = 'https://ustanomi.com/payment/return';
    test('ok', () {
      expect(paymentReturnResult('$base?result=ok'), PaymentReturnResult.ok);
    });
    test('fail', () {
      expect(
          paymentReturnResult('$base?result=fail'), PaymentReturnResult.fail);
    });
    test('missing or odd value is unknown', () {
      expect(paymentReturnResult(base), PaymentReturnResult.unknown);
      expect(
          paymentReturnResult('$base?result=OK2'), PaymentReturnResult.unknown);
    });
    test('server return urls are recognised as our return path', () {
      // Same shape as includes/payments/paytr_callback.php paytr_return_urls().
      expect(isPaymentReturnUrl('$base?result=ok', 'https://ustanomi.com'),
          isTrue);
      expect(isPaymentReturnUrl('$base?result=fail', 'https://ustanomi.com'),
          isTrue);
    });
  });

  group('paymentReturnMessage', () {
    test('each outcome has its own text', () {
      final Set<String> texts = <String>{
        paymentReturnMessage(PaymentReturnResult.ok),
        paymentReturnMessage(PaymentReturnResult.fail),
        paymentReturnMessage(PaymentReturnResult.unknown),
      };
      expect(texts.length, 3);
    });
    test('closing the screen is treated like an unfinished payment', () {
      expect(paymentReturnMessage(null),
          paymentReturnMessage(PaymentReturnResult.unknown));
    });
    test('ok never claims the money is already held', () {
      expect(paymentReturnMessage(PaymentReturnResult.ok),
          contains('doğrulanıyor'));
    });
  });

  group('PAYMENT_FAILED job status', () {
    test('has a Turkish label', () {
      expect(escrowStatusLabel('PAYMENT_FAILED'), 'Ödeme başarısız');
    });
  });

  // ThreeDSecureScreen / OffersScreen need a webview platform, so the wiring
  // is checked statically (same approach as payment_return_test.dart).
  test(
      '3DS screen pops the parsed result, offers screen refreshes server state',
      () {
    final String screen =
        File('lib/features/payments/three_d_secure_screen.dart')
            .readAsStringSync();
    expect(screen.contains('pop(paymentReturnResult(request.url))'), isTrue);
    final String offers =
        File('lib/features/requests/offers_screen.dart').readAsStringSync();
    expect(offers.contains('MaterialPageRoute<PaymentReturnResult>'), isTrue);
    expect(offers.contains('ref.invalidate(leadsProvider)'), isTrue);
    expect(screen.contains('request.isMainFrame'), isTrue);
    expect(screen.indexOf('await controller.setNavigationDelegate'),
        lessThan(screen.indexOf('await controller.loadRequest')));
  });
}
