import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/phone.dart';

void main() {
  group('normalizeTrMobile', () {
    test('accepts common formats', () {
      for (final String input in <String>[
        '0532 123 45 67',
        '5321234567',
        '+90 532 123 45 67',
        '905321234567',
      ]) {
        expect(normalizeTrMobile(input), '+905321234567', reason: input);
      }
    });
    test('rejects landline and short numbers', () {
      expect(normalizeTrMobile('0212 123 45 67'), isNull);
      expect(normalizeTrMobile('53212'), isNull);
    });
    test('masks for display',
        () => expect(maskTrMobile('+905321234567'), '+90 532 *** ** 67'));
  });

  group('SessionInterceptor.storeSetCookies', () {
    test('stores and deletes cookies', () {
      final SessionInterceptor s = SessionInterceptor()
        ..storeSetCookies(<String>['PHPSESSID=abc; path=/; HttpOnly', 'x=1']);
      expect(s.cookies, <String, String>{'PHPSESSID': 'abc', 'x': '1'});
      s.storeSetCookies(
          <String>['x=deleted; expires=Thu, 01 Jan 1970 00:00:00 GMT']);
      expect(s.cookies.containsKey('x'), isFalse);
    });
  });

  group('AuthController (demo repository)', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer(overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        ]));
    tearDown(() => c.dispose());

    AuthController ctl() => c.read(authControllerProvider.notifier);
    AuthState st() => c.read(authControllerProvider);

    test('rejects invalid phone without calling backend', () async {
      await ctl().requestCode(rawPhone: '123', serviceTitle: 'Tesisat');
      expect(st().step, OtpStep.enterPhone);
      expect(st().error, isNotNull);
    });

    test('full flow: send code, wrong code, right code', () async {
      await ctl().requestCode(
          rawPhone: '0532 123 45 67', serviceTitle: 'Banyo tesisatı');
      expect(st().step, OtpStep.enterCode);
      expect(st().phone, '+905321234567');

      await ctl().verify('000000', ageConfirmed: true);
      expect(st().step, OtpStep.enterCode);
      expect(st().error, contains('hatalı'));

      await ctl().verify(kDemoOtp, ageConfirmed: true);
      expect(st().isLoggedIn, isTrue);
      expect(st().leadId, 1);
      expect(st().error, isNull);
    });

    test('resend is blocked during cooldown', () async {
      await ctl().requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      final DateTime? first = st().resendAvailableAt;
      await ctl().resend();
      expect(st().resendAvailableAt, first);
    });
  });
}
