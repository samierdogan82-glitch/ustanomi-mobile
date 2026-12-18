import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';

/// Lets the OTP send succeed (so the screen reaches the code step) but
/// refuses every verify with the configured [errorCode] (429/409) to drive
/// the "Destek" link.
class _VerifyErrorAuthRepository implements AuthRepository {
  _VerifyErrorAuthRepository(this.error);
  final ApiException error;

  @override
  Future<String> sendOtp(
          {required String phone,
          required String serviceTitle,
          String? category}) =>
      Future.value('Kod gönderildi.');

  @override
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = '',
    String? birthDate,
  }) =>
      Future.error(error);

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
  testWidgets('demo OTP flow verifies and reports lead id',
      (WidgetTester tester) async {
    int? verifiedLead;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child: MaterialApp(
        home: OtpLoginScreen(
          initialServiceTitle: 'Banyo tesisatı',
          onVerified: (int id) => verifiedLead = id,
        ),
      ),
    ));

    expect(find.text('Banyo tesisatı'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '532 123 45 67');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Kodu girin'), findsOneWidget);
    expect(find.textContaining('+90 532 *** ** 67'), findsOneWidget);

    // 18+ / legal texts consent is required before the code is accepted.
    await tester.tap(find.byKey(const Key('consent-checkbox')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), kDemoOtp);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(); // verification result
    await tester.pump(); // account persisted, state published

    expect(verifiedLead, 1);
  });

  testWidgets('shows validation error for bad phone',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child:
          const MaterialApp(home: OtpLoginScreen(initialServiceTitle: 'Boya')),
    ));
    await tester.enterText(find.byType(TextField).at(1), '123');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump();
    expect(find.textContaining('Geçerli bir cep telefonu'), findsOneWidget);
  });

  testWidgets('OTP_LOCKED shows the Destek link', (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(_VerifyErrorAuthRepository(
            ApiException('Çok fazla hatalı deneme.',
                errorCode: kErrorOtpLocked, statusCode: 429))),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child:
          const MaterialApp(home: OtpLoginScreen(initialServiceTitle: 'Boya')),
    ));
    await tester.enterText(find.byType(TextField).at(1), '532 123 45 67');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.textContaining('Destek', skipOffstage: false), findsNothing);

    await tester.tap(find.byKey(const Key('consent-checkbox')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(); // verification result

    expect(find.textContaining('Destek: $kSupportEmail', skipOffstage: false),
        findsOneWidget);
  });

  testWidgets('PHONE_REVIEW_REQUIRED shows the Destek link',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(_VerifyErrorAuthRepository(
            ApiException('Bu numara için destek ekibiyle iletişime geçin.',
                errorCode: kErrorPhoneReviewRequired, statusCode: 409))),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child:
          const MaterialApp(home: OtpLoginScreen(initialServiceTitle: 'Boya')),
    ));
    await tester.enterText(find.byType(TextField).at(1), '532 123 45 67');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('consent-checkbox')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(find.textContaining('destek ekibiyle', skipOffstage: false),
        findsOneWidget);
    expect(find.textContaining('Destek: $kSupportEmail', skipOffstage: false),
        findsOneWidget);
  });
}
