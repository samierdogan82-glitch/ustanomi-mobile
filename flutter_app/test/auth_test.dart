import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/phone.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';

/// Repository stub that lets sendOtp/verifyOtp succeed normally except for
/// the one call [failOn] names, which refuses with [errorCode] — enough to
/// reach either call's AuthController.copyWith(..., supportNeeded: ...)
/// without a real backend.
class _LockedAuthRepository implements AuthRepository {
  _LockedAuthRepository({required this.failOn, required this.errorCode});
  final String failOn; // 'send' or 'verify'
  final String errorCode;

  ApiException get _locked =>
      ApiException('Kilitlendi.', errorCode: errorCode, statusCode: 429);

  @override
  Future<String> sendOtp(
      {required String phone,
      required String serviceTitle,
      String? category}) async {
    if (failOn == 'send') throw _locked;
    return 'Kod gönderildi.';
  }

  @override
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = '',
    String? birthDate,
  }) async {
    if (failOn == 'verify') throw _locked;
    return const OtpVerification(leadId: 1, message: 'Doğrulandı.');
  }

  @override
  Future<AuthUser> acceptTerms({String termsVersion = ''}) =>
      throw UnimplementedError();
  @override
  Future<AuthUser?> currentUser() => throw UnimplementedError();
  @override
  Future<AuthUser> updateProfile(ProfileUpdate update) =>
      throw UnimplementedError();
  @override
  Future<AuthUser> becomePro(ProApplication application) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() => throw UnimplementedError();
}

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
      for (final raw in [
        '+15551234567',
        '+5321234567',
        '+905321234567x',
        '++905321234567',
        '053212345678',
        '5+321234567',
        '+902121234567',
        '+90 532 123 45 67\n'
      ]) {
        expect(normalizeTrMobile(raw), isNull, reason: raw);
        expect(maskTrMobile(raw), '***');
      }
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

  group('AuthController (OTP lock error codes)', () {
    test('OTP_PHONE_LOCKED on requestCode sets supportNeeded', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(_LockedAuthRepository(
            failOn: 'send', errorCode: kErrorOtpPhoneLocked)),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      expect(c.read(authControllerProvider).supportNeeded, isTrue);
      expect(c.read(authControllerProvider).error, isNotNull);
      c.dispose();
    });

    test('OTP_LOCKED on verify sets supportNeeded', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(_LockedAuthRepository(
            failOn: 'verify', errorCode: kErrorOtpLocked)),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      // sendOtp succeeds on this stub (failOn is 'verify'), so this reaches
      // enterCode and sets state.phone the normal way, same as any other
      // test here.
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      expect(c.read(authControllerProvider).step, OtpStep.enterCode);
      expect(c.read(authControllerProvider).supportNeeded, isFalse);

      await ctl.verify('000000', ageConfirmed: true);
      expect(c.read(authControllerProvider).supportNeeded, isTrue);
      expect(c.read(authControllerProvider).error, isNotNull);
      c.dispose();
    });

    test('a verified answer without a user does not sign anyone in', () async {
      // failOn 'send' never fires on verify: the stub answers without a user.
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(
            _LockedAuthRepository(failOn: 'none', errorCode: '')),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      await ctl.verify('123456', ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.user, isNull);
      expect(s.isLoggedIn, isFalse);
      expect(s.step, OtpStep.enterCode);
      expect(s.error, isNotNull);
      c.dispose();
    });

    test('a plain wrong-code error does not set supportNeeded', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      ]);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');
      await ctl.verify('000000', ageConfirmed: true);
      expect(c.read(authControllerProvider).error, isNotNull);
      expect(c.read(authControllerProvider).supportNeeded, isFalse);
      c.dispose();
    });
  });
}
