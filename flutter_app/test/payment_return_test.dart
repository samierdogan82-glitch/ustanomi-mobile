import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/features/payments/payment_return.dart';

void main() {
  group('isPaymentReturnUrl', () {
    const String base = 'https://ustanomi.com';

    test('matches our own return path', () {
      expect(isPaymentReturnUrl('$base$kPaymentReturnPath?result=ok', base),
          isTrue);
    });
    test('exact return path, origin and one known result only', () {
      for (final url in [
        '$base/payment/return-extra?result=ok',
        '$base/payment/return?result=ok#x',
        '$base/payment/return?result=ok&result=fail',
        '$base/payment/return?status=ok',
        '$base/a/../payment/return?result=ok',
        '$base/payment/%72eturn?result=ok',
        'https://x@ustanomi.com/payment/return?result=ok',
        'https://ustanomi.com:444/payment/return?result=ok',
        'http://ustanomi.com/payment/return?result=ok',
      ]) {
        expect(isPaymentReturnUrl(url, base), isFalse, reason: url);
      }
      expect(
          isPaymentReturnUrl(
              '$base/v1/payment/return?result=fail', '$base/v1/'),
          isTrue);
      expect(
          isPaymentReturnUrl(
              'https://ustanomi.com/payment/return?result=ok',
              'https://api.ustanomi.com',
              publicBase: 'https://ustanomi.com'),
          isTrue);
    });

    test('PayTR hosted URL is strict; 3DS navigation allows bank HTTPS hosts',
        () {
      const path = '/odeme/guvenli/token_123';
      expect(isPaymentStartUrl('https://www.paytr.com$path'), isTrue);
      expect(isPaymentNavigationUrl('https://www.paytr.com/next'), isTrue);
      expect(isPaymentNavigationUrl('https://acs.bank.example.com/3ds/challenge'),
          isTrue);
      expect(isPaymentStartUrl('https://acs.bank.example.com$path'), isFalse);
      expect(isPaymentStartUrl('https://www.paytr.com/next'), isFalse);
      for (final origin in [
        'javascript:',
        'data:',
        'file://',
        'intent://pay',
        'http://www.paytr.com',
        'https://localhost',
        'https://127.0.0.1',
        'https://192.168.1.1',
        'https://[::1]',
        'https://www.paytr.com@other.test',
        'https://x@www.paytr.com',
        'https://www.paytr.com:444',
        'https://www%2epaytr.com',
        r'https://www.paytr.com\@other.test'
      ]) {
        expect(isPaymentStartUrl('$origin$path'), isFalse, reason: origin);
        expect(isPaymentNavigationUrl('$origin$path'), isFalse, reason: origin);
      }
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
    test('matches publicBase when API base and returnBaseUrl differ (R-1)', () {
      expect(
          isPaymentReturnUrl(
              'https://ustanomi.com$kPaymentReturnPath?result=ok',
              'https://api.example.com',
              publicBase: 'https://ustanomi.com'),
          isTrue);
      expect(
          isPaymentReturnUrl(
              'https://evil.example$kPaymentReturnPath?result=ok',
              'https://api.example.com',
              publicBase: 'https://ustanomi.com'),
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
    expect(src.contains('returnBaseUrl: r.returnBaseUrl'), isTrue);
    expect(src.contains("import '../payments/three_d_secure_screen.dart';"),
        isTrue);
  });
}
