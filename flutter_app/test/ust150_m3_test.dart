import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/legal/legal_screen.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';

const pro = AuthUser(
    id: 51, displayName: 'Örnek', role: 'MASTER', isVerifiedMaster: true);
const customer = AuthUser(id: 52, displayName: 'Müşteri', role: 'CUSTOMER');
const masked = 'TR33******************1326';
const surface = Key('m3');
const valid = {
  'legalName': 'Örnek Usta',
  'ibanMasked': masked,
  'ibanLast4': '1326',
  'status': 'PROVIDER_PENDING'
};
const draft = PayoutProfileDraft(
    legalName: 'Örnek Usta',
    taxId: '1234567890',
    iban: 'TR330006100519786457841326');

class Account extends AuthController {
  Account(this.user);
  final AuthUser? user;
  @override
  AuthState build() => user == null
      ? const AuthState()
      : AuthState(step: OtpStep.verified, user: user);
  void change(AuthUser next) =>
      state = AuthState(step: OtpStep.verified, user: next);
}

class LocalApi extends Fake implements ApiClient {
  int calls = 0, posts = 0;
  Object? reply = {'status': 'ok', 'profile': valid};
  Object? postReply = {'status': 'ok', 'profile': valid};
  @override
  Future<Object?> get(String path, {Map<String, Object?>? query}) async {
    expect(path, kPayoutProfilePath);
    calls++;
    if (reply is Exception) throw reply!;
    return reply;
  }

  @override
  Future<Object?> post(String path, Map<String, Object?> body) async {
    expect(path, kPayoutProfilePath);
    expect(body.keys, unorderedEquals(['legalName', 'taxId', 'iban']));
    posts++;
    if (postReply is Exception) throw postReply!;
    return postReply;
  }
}

void main() {
  late LocalApi api;
  late Account account;
  late ProviderContainer c;
  setUp(() {
    api = LocalApi();
  });
  Future<void> open(WidgetTester t,
      {AuthUser? user = pro,
      String? route,
      double scale = 1,
      Size size = const Size(390, 844)}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    account = Account(user);
    c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(() => account),
      payoutProfileRepositoryProvider
          .overrideWithValue(ApiPayoutProfileRepository(api)),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    ]);
    addTearDown(c.dispose);
    Widget wrap(BuildContext ctx, Widget? child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!);
    final Widget app;
    if (route == null) {
      app = MaterialApp(
          debugShowCheckedModeBanner: false,
          home: const PayoutProfileScreen(),
          builder: wrap);
    } else {
      final router = c.read(routerProvider);
      router.go(route);
      app = MaterialApp.router(
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          builder: wrap);
    }
    await t.pumpWidget(UncontrolledProviderScope(
        container: c, child: RepaintBoundary(key: surface, child: app)));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      await t.scrollUntilVisible(find.text(text), 200,
          scrollable: find.byType(Scrollable).first);
    }
    final target = find.text(text).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> fill(WidgetTester t) async {
    await t.enterText(find.widgetWithText(TextField, 'IBAN'), draft.iban);
    await t.enterText(
        find.widgetWithText(TextField, 'T.C. Kimlik No veya Vergi No'),
        draft.taxId);
  }

  test('API accepts an explicit empty profile and rejects unsafe envelopes',
      () async {
    final repo = ApiPayoutProfileRepository(api);
    api.reply = {'status': 'ok', 'profile': null};
    expect(await repo.load(), isNull);
    for (final bad in <Object?>[
      null,
      {},
      {'status': 'error', 'profile': valid},
      for (final entry in [
        {'ibanMasked': draft.iban},
        {'ibanLast4': '9999'},
        {'status': 'UNKNOWN'},
        {'legalName': ''}
      ])
        {
          'status': 'ok',
          'profile': {...valid, ...entry}
        },
    ]) {
      api.reply = bad;
      await expectLater(repo.load(), throwsA(isA<ApiException>()));
    }
    api.postReply = {
      'status': 'ok',
      'profile': {
        ...valid,
        'ibanMasked': 'TR33******************0000',
        'ibanLast4': '0000'
      }
    };
    await expectLater(repo.save(draft), throwsA(isA<ApiException>()));
    api.postReply = {'status': 'ok', 'profile': valid};
    expect((await repo.save(draft)).isReady, isFalse);
  });
  for (final u in [
    null,
    customer,
    const AuthUser(id: 53, displayName: 'A', role: 'ADMIN'),
    const AuthUser(id: 54, displayName: 'M', role: 'MASTER', needsConsent: true)
  ]) {
    testWidgets('no payout read for ${u?.id}', (t) async {
      await open(t, user: u);
      expect(find.byType(TextField), findsNothing);
      expect(api.calls, 0);
    });
  }
  testWidgets('read error is not an empty form, retry shows only mask',
      (t) async {
    api.reply = ApiException('private');
    await open(t);
    expect(find.textContaining('private'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    api.reply = {'status': 'ok', 'profile': valid};
    await tap(t, 'Tekrar dene');
    expect(find.text(masked), findsOneWidget);
    expect(find.text('Onay bekliyor'), findsOneWidget);
    for (final f in t.widgetList<TextField>(find.byType(TextField)).skip(1)) {
      expect(f.obscureText, isTrue);
    }
  });
  testWidgets('validation, 409, retry, no leaked server detail', (t) async {
    await open(t);
    await tap(t, 'Kaydet');
    expect(api.posts, 0);
    await fill(t);
    api.postReply = ApiException('raw-detail',
        statusCode: 409, errorCode: 'PAYOUT_CHANGE_LOCKED');
    await tap(t, 'Kaydet');
    expect(find.textContaining('Ödeme aktarımı'), findsOneWidget);
    expect(find.textContaining('raw-detail'), findsNothing);
    api.postReply = {'status': 'ok', 'profile': valid};
    await tap(t, 'Kaydet');
    expect(api.posts, 2);
    expect(find.text('Ödeme bilgileri kaydedildi.'), findsOneWidget);
    expect(
        t
            .widget<TextField>(find.widgetWithText(TextField, 'IBAN'))
            .controller!
            .text,
        isEmpty);
  });
  testWidgets('late save never confirms for another session', (t) async {
    final result = Completer<Object?>();
    api.postReply = result.future;
    await open(t);
    await fill(t);
    await t.tap(find.text('Kaydet'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(api.posts, 1);
    account.change(customer);
    await t.pump();
    result.complete({'status': 'ok', 'profile': valid});
    await t.pumpAndSettle();
    expect(find.textContaining('kaydedildi'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(masked), findsNothing);
  });
  testWidgets('131 → 132 → KVKK → library and return via actual router',
      (t) async {
    await open(t, route: kPayoutProfilePathRoute);
    await tap(t, 'Bu bilgilere neden ihtiyaç var?');
    await tap(t, 'Veri işleme bilgisi');
    expect(find.text('KVKK Aydınlatma Metni'), findsOneWidget);
    await t.tap(find.byTooltip('Sözleşmeler ve gizlilik'));
    await t.pumpAndSettle();
    await tap(t, 'Ön bilgilendirme formu');
    expect(find.text('TEMSİLİ BELGE'), findsOneWidget);
    await tap(t, 'İptal ve itiraz');
    await tap(t, 'Kapat');
    await tap(t, 'Belgelere dön');
    await tap(t, 'Hesap silme');
    expect(find.text('Hesap Silme'), findsOneWidget);
    final router = c.read(routerProvider);
    for (var i = 0; i < 3; i++) {
      router.pop();
      await t.pumpAndSettle();
    }
    expect(find.byType(PayoutProfileScreen), findsOneWidget);
    expect(api.posts, 0);
  });
  testWidgets('small keyboard 200 percent and sheet dismissal', (t) async {
    await open(t, scale: 2, size: const Size(320, 568));
    t.view.viewInsets = const FakeViewPadding(bottom: 210);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Ödeme hesabı'));
    await t.pumpAndSettle();
    await tap(t, 'Anladım');
    expect(t.takeException(), isNull);
    expect(api.posts, 0);
  });
  testWidgets('direct 134 returns to 133, rules and support are read-only',
      (t) async {
    await open(t,
        route: '/legal/ornek-on-bilgilendirme',
        size: const Size(320, 568),
        scale: 2);
    await tap(t, 'Belgelere dön');
    await tap(t, 'Topluluk kuralları');
    await tap(t, 'Kapat');
    await tap(t, 'Destek al');
    expect(find.textContaining('gönderilmez'), findsOneWidget);
    await tap(t, 'Kapat');
    expect(api.calls + api.posts, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('actual offer still fills its own pre-information page',
      (t) async {
    const offer = Offer(
        offerId: 1,
        leadId: 2,
        subMerchantId: 'synthetic',
        proDisplayName: 'Sentetik İşletme',
        category: 'Test',
        priceKurus: 125000,
        estimatedDuration: '2 gün',
        warrantyLabel: 'Ek garanti yok',
        proposalNote: '',
        state: 'PENDING');
    await t.pumpWidget(const MaterialApp(
        home: LegalScreen(slug: 'on-bilgilendirme', offer: offer)));
    expect(find.textContaining('Sentetik İşletme'), findsOneWidget);
    expect(find.textContaining('Yılmaz Ahşap'), findsNothing);
  });
  if (const bool.fromEnvironment('M3_RENDER')) {
    testWidgets('four local references', (t) async {
      await t.runAsync(() async {
        final bytes =
            await File(Platform.environment['UST_RENDER_FONT']!).readAsBytes();
        await (FontLoader('Roboto')
              ..addFont(Future.value(ByteData.sublistView(bytes))))
            .load();
        await (FontLoader('MaterialIcons')
              ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
            .load();
      });
      Future<void> shot(int n) async {
        await t.pumpAndSettle();
        await expectLater(find.byKey(surface),
            matchesGoldenFile('../../docs/kanit/ust150-m3/$n.png'));
      }

      await open(t, route: kPayoutProfilePathRoute);
      await shot(131);
      await tap(t, 'Bu bilgilere neden ihtiyaç var?');
      await shot(132);
      await tap(t, 'Anladım');
      c.read(routerProvider).go('/legal/belgeler');
      await shot(133);
      await tap(t, 'Ön bilgilendirme formu');
      await shot(134);
    });
  }
}
