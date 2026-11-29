import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/payments/payment_return.dart';

void main() {
  group('isPaymentReturnUrl', () {
    const String base = 'https://ustanomi.com';

    test('matches our own return path', () {
      expect(isPaymentReturnUrl('$base$kPaymentReturnPath?status=ok', base),
          isTrue);
    });
    test('rejects the provider 3DS page itself', () {
      expect(isPaymentReturnUrl('https://provider.example/3ds/abc', base),
          isFalse);
    });
    test('rejects a look-alike host', () {
      expect(
          isPaymentReturnUrl(
              'https://not-ustanomi.com$kPaymentReturnPath', base),
          isFalse);
    });
    test('never matches when the api base is unset (demo mode)', () {
      expect(isPaymentReturnUrl('$base$kPaymentReturnPath', ''), isFalse);
    });
  });

  // ThreeDSecureScreen itself is not pumped here: webview_flutter needs a
  // real platform registration that a plain `flutter test` run does not
  // provide (no Android/iOS host), so it is verified instead by the
  // Android APK / iOS (unsigned) CI jobs actually compiling it. This is a
  // static check that the checkout flow wires it in correctly.
  test('offers_screen.dart pushes the 3DS webview when requiresAction is set',
      () {
    final String src =
        File('lib/features/requests/offers_screen.dart').readAsStringSync();
    expect(src.contains('r.requiresAction'), isTrue);
    expect(src.contains('ThreeDSecureScreen('), isTrue);
    expect(src.contains("import '../payments/three_d_secure_screen.dart';"),
        isTrue);
  });
}
