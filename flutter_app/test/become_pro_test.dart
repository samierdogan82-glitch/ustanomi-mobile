import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/become_pro_screen.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/kyc_documents_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/kyc_status_card.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';

Future<ProviderContainer> _signedIn(String phone) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    kycDocumentsRepositoryProvider
        .overrideWithValue(DemoKycDocumentsRepository()),
    kycDocumentPickerProvider.overrideWithValue(() async => '/tmp/id.jpg'),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Boya');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester, [int ms = 400]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

void _tallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  test('demo repository turns the customer into a pending pro', () async {
    final DemoAuthRepository repo = DemoAuthRepository();
    const ProApplication app = ProApplication(
      fullName: 'Ayşe Yılmaz',
      tckn: '10000000146',
      professionTitle: 'Boyacı',
      city: 'Ankara',
      handle: 'ayse_boya',
      documents: <KycDocument>[
        KycDocument(id: 1, category: 'ID_CARD', localPath: 'x.jpg')
      ],
      escrowConsent: true,
    );
    final AuthUser u = await repo.becomePro(app);
    expect(u.isPro, isTrue);
    expect(u.isVerifiedMaster, isFalse);
    expect(u.kycStatus, KycStatus.pending);
    expect(u.handle, '@ayse_boya');
    expect(u.canApplyForPro, isFalse);
    await expectLater(
        repo.becomePro(app.copyWith(escrowConsent: false)), throwsException);
    await expectLater(
        repo.becomePro(app.copyWith(handle: 'demo_usta')), throwsException,
        reason: 'handle taken -> 409');
  });

  test('AuthUser carries kyc fields through json', () {
    final AuthUser u = AuthUser.fromJson(<String, Object?>{
      'id': 5,
      'fullName': 'X',
      'role': 'MASTER',
      'kycStatus': 'REJECTED',
      'rejectionReason': 'Belge okunaksız',
    });
    expect(u.kycRejected, isTrue);
    expect(u.kycRejectionReason, 'Belge okunaksız');
    expect(u.canApplyForPro, isTrue);
    final AuthUser back = AuthUser.fromJson(u.toJson());
    expect(back.kycStatus, 'REJECTED');
    expect(back.kycRejectionReason, 'Belge okunaksız');
    expect(
        AuthUser.fromJson(<String, Object?>{'id': 1, 'role': 'CUSTOMER'})
            .kycStatus,
        KycStatus.none);
  });

  testWidgets('customer sees the become-pro card, verified pro sees Onaylı',
      (WidgetTester tester) async {
    _tallPhone(tester);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: ProfileScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Hizmet vermek istiyorum'), findsOneWidget);
    expect(find.byType(KycStatusCard), findsNothing);

    final ProviderContainer pro =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(pro.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: pro, child: const MaterialApp(home: ProfileScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Hizmet vermek istiyorum'), findsNothing);
    expect(find.text('Onaylı'), findsOneWidget);
  });

  testWidgets('three steps in demo mode end with a Bekliyor status card',
      (WidgetTester tester) async {
    _tallPhone(tester);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    bool submitted = false;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            home: BecomeProScreen(onSubmitted: () => submitted = true))));
    await tester.pump();

    // Step 1: identity. A typo in the TCKN is caught locally.
    await tester.enterText(
        find.widgetWithText(TextField, 'Ad soyad'), 'Ayşe Yılmaz');
    await tester.enterText(
        find.widgetWithText(TextField, 'T.C. Kimlik No'), '10000000147');
    await tester.tap(find.byKey(const Key('pro-primary')));
    await tester.pump();
    expect(find.text('Geçersiz T.C. Kimlik Numarası.'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'T.C. Kimlik No'), '10000000146');
    await tester.tap(find.byKey(const Key('pro-primary')));
    await tester.pump();

    // Step 2: profession (city defaults to İstanbul).
    expect(find.widgetWithText(TextField, 'Meslek başlığı'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pro-primary')));
    await tester.pump();
    expect(find.text('Meslek başlığı gerekli.'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Meslek başlığı'), 'Boyacı');
    await tester.enterText(
        find.widgetWithText(TextField, 'Kullanıcı adı'), 'ayse_boya');
    await tester.tap(find.byKey(const Key('pro-primary')));
    await tester.pump();

    // Step 3: documents + consent.
    expect(find.text('İncelemeye gönder'), findsOneWidget);
    await tester.tap(find.text('İncelemeye gönder'));
    await tester.pump();
    expect(find.text('Kimlik belgenizi yükleyin.'), findsOneWidget);
    expect(c.read(authControllerProvider).isPro, isFalse);

    await tester.tap(find.text('Kimlik fotoğrafı ekle'));
    await _settle(tester, 200);
    expect(find.text('Yüklendi'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('İncelemeye gönder'));
    await _settle(tester);
    await _settle(tester);

    expect(find.text('İnceleme sürüyor'), findsOneWidget);
    expect(submitted, isFalse);
    await tester.tap(find.text('Profile dön'));
    await tester.pump();
    expect(submitted, isTrue);
    final AuthState s = c.read(authControllerProvider);
    expect(s.isPro, isTrue);
    expect(s.user?.kycStatus, KycStatus.pending);
    expect(s.user?.isVerifiedMaster, isFalse);
    expect(s.user?.handle, '@ayse_boya');

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: ProfileScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Bekliyor'), findsOneWidget);
    expect(find.text('Hizmet vermek istiyorum'), findsNothing);
  });
}
