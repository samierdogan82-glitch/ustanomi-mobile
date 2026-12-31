import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/become_pro_screen.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/kyc_documents_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/pro_application.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/kyc_status_card.dart';

const customer = AuthUser(
    id: 42,
    role: 'CUSTOMER',
    displayName: 'Emre Yılmaz',
    city: 'Konya',
    serviceDistricts: ['Selçuklu'],
    professionTitle: 'Özel Mobilya & İç Mimari',
    handle: '@emreyilmaz');
const pending = AuthUser(
    id: 42,
    role: 'MASTER',
    displayName: 'Emre Yılmaz',
    kycStatus: KycStatus.pending);
const denied = AuthUser(
    id: 42,
    role: 'MASTER',
    displayName: 'Emre Yılmaz',
    professionTitle: 'Özel Mobilya & İç Mimari',
    handle: '@emreyilmaz',
    kycStatus: KycStatus.rejected,
    kycRejectionReason: 'Yüklenen belgenin alt kısmı okunmuyor.');
const approved = AuthUser(
    id: 42,
    role: 'MASTER',
    displayName: 'Emre Yılmaz',
    isVerifiedMaster: true,
    kycStatus: KycStatus.approved);
const card =
    KycDocument(id: 15, category: 'ID_CARD', localPath: 'never-serialize');
const good = ProApplication(
    fullName: 'Emre Yılmaz',
    tckn: '10000000146',
    professionTitle: 'Boyacı',
    city: 'Konya',
    handle: 'emreyilmaz',
    documents: [card],
    escrowConsent: true);

class Session extends AuthController {
  Session(this.initial);
  final AuthUser initial;
  @override
  AuthState build() => AuthState(step: OtpStep.verified, user: initial);
  void switchTo(AuthUser user) =>
      state = AuthState(step: OtpStep.verified, user: user);
}

class Api extends Fake implements ApiClient {
  Object? uploadReply = {'success': true, 'id': 15};
  Object? reply = {'status': 'ok', 'user': pending.toJson()};
  Object? readReply = {'user': pending.toJson()};
  int uploads = 0, posts = 0;
  Map<String, Object?>? form;
  @override
  bool get hasSession => true;
  @override
  Future<Object?> get(String path, {Map<String, Object?>? query}) async {
    expect(path, endsWith('/me.php'));
    if (readReply is Exception) throw readReply!;
    return readReply;
  }

  @override
  Future<Object?> post(String path, Map<String, Object?> body) async {
    posts++;
    form = body;
    expect(path, endsWith('/me.php'));
    if (reply is Exception) throw reply!;
    return reply;
  }

  @override
  Future<Object?> upload(String path,
      {required String fileField,
      required String filePath,
      required Map<String, Object?> fields,
      Map<String, String> extraFiles = const {},
      void Function(double)? onProgress,
      CancelToken? cancelToken}) async {
    uploads++;
    expect(path, kKycUploadPath);
    expect(fileField, 'document');
    expect(fields['doc_category'], isIn(['ID_CARD', 'CERTIFICATE']));
    onProgress?.call(.5);
    if (uploadReply is Exception) throw uploadReply!;
    return uploadReply;
  }
}

const surface = Key('m2-screen');
void main() {
  late Api api;
  late Session auth;
  late ProviderContainer c;
  ProviderContainer create([AuthUser u = customer, KycDocumentPicker? picker]) {
    api = Api();
    auth = Session(u);
    c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(() => auth),
      authRepositoryProvider.overrideWithValue(ApiAuthRepository(api)),
      kycDocumentsRepositoryProvider
          .overrideWithValue(ApiKycDocumentsRepository(api)),
      kycDocumentPickerProvider
          .overrideWithValue(picker ?? () async => 'synthetic.jpg'),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> open(WidgetTester t,
      {AuthUser u = customer,
      double width = 390,
      double scale = 1,
      KycDocumentPicker? picker,
      bool route = false}) async {
    t.view.physicalSize = Size(width, width == 320 ? 568 : 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    create(u, picker);
    Widget wrap(BuildContext ctx, Widget? child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!);
    final Widget app;
    if (route) {
      final GoRouter router = c.read(routerProvider);
      router.go('/become-pro');
      app = MaterialApp.router(
          routerConfig: router,
          builder: wrap,
          debugShowCheckedModeBanner: false);
    } else {
      app = MaterialApp(
          builder: wrap,
          home: const BecomeProScreen(),
          debugShowCheckedModeBanner: false);
    }
    await t.pumpWidget(UncontrolledProviderScope(
        container: c, child: RepaintBoundary(key: surface, child: app)));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, Finder f, {bool settle = true}) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    if (settle) await t.pumpAndSettle();
  }

  Future<void> next(WidgetTester t, {bool settle = true}) =>
      press(t, find.byKey(const Key('pro-primary')), settle: settle);
  Future<void> identity(WidgetTester t) async {
    await t.enterText(
        find.widgetWithText(TextField, 'T.C. Kimlik No'), good.tckn);
    await t.pumpAndSettle();
  }

  Future<void> docs(WidgetTester t) async {
    await identity(t);
    await next(t);
    await next(t);
    expect(find.text('Belgelerini kontrol et'), findsOneWidget);
  }

  Future<void> attach(WidgetTester t) async {
    await press(t, find.text('Kimlik fotoğrafı ekle'));
    await press(t, find.byType(Checkbox));
  }

  test('guest / suspended / pending and admin restrictions', () {
    expect(appRedirect(const AuthState(), Uri.parse('/become-pro')),
        startsWith('/login'));
    expect(
        suspensionRedirect(
            const AuthState(suspendedReason: 'test'), '/become-pro'),
        isNotNull);
    expect(pending.canApplyForPro, isFalse);
    expect(approved.canApplyForPro, isFalse);
    expect(denied.canApplyForPro, isTrue);
    expect(customer.copyWith(role: 'ADMIN').canApplyForPro, isFalse);
  });
  test('K3 district, identity and private upload validation', () {
    expect(good.validate(), isEmpty);
    expect(good.copyWith(serviceDistricts: ['Meram', 'Meram']).validate(),
        contains('serviceDistricts'));
    expect(good.copyWith(serviceDistricts: ['Kadıköy']).validate(),
        contains('serviceDistricts'));
    expect(good.copyWith(documents: [card, card]).validate(),
        contains('documentIds'));
    expect(good.copyWith(escrowConsent: false).validate(),
        contains('escrowConsent'));
    expect(good.toJson().toString(), isNot(contains('never-serialize')));
  });
  test('upload rejects zero, false-success and unexpected type', () async {
    final fake = Api();
    final repo = ApiKycDocumentsRepository(fake);
    for (final v in [
      {'success': true, 'id': 0},
      {'success': false, 'id': 4},
      null
    ]) {
      fake.uploadReply = v;
      await expectLater(
          repo.upload('ID_CARD', 'sample'), throwsA(isA<ApiException>()));
    }
    await expectLater(
        repo.upload('SITE_PHOTO', 'sample'), throwsA(isA<ApiException>()));
    expect(fake.uploads, 3);
  });
  test('stale submission cannot grant access after switching accounts',
      () async {
    create();
    final ctrl = c.read(authControllerProvider.notifier);
    final waiting = Completer<Object?>();
    api.reply = waiting.future;
    final result = ctrl.becomePro(good);
    auth.switchTo(
        const AuthUser(id: 7, role: 'CUSTOMER', displayName: 'İkinci'));
    waiting.complete({'user': pending.toJson()});
    await expectLater(result, throwsA(isA<ApiException>()));
    expect(c.read(authControllerProvider).user?.id, 7);
    expect(c.read(authControllerProvider).isPro, isFalse);
  });
  testWidgets('router opens the application and legal page with return',
      (t) async {
    await open(t, route: true);
    expect(find.byType(BecomeProScreen), findsOneWidget);
    await press(t, find.text('Veri kullanımı ve gizlilik'));
    final router = c.read(routerProvider);
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/legal/kvkk');
    router.pop();
    await t.pumpAndSettle();
    expect(find.text('Kimliğini doğrula'), findsOneWidget);
  });
  testWidgets(
      '320dp 200% keyboard, validation, retry, duplicate prevention and status',
      (t) async {
    await open(t, width: 320, scale: 2);
    t.view.viewInsets = const FakeViewPadding(bottom: 210);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    await next(t);
    expect(find.textContaining('Numaranızı girin'), findsOneWidget);
    await identity(t);
    await next(t);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await next(t);
    api.uploadReply = ApiException('PRIVATE', statusCode: 429);
    await press(t, find.text('Kimlik fotoğrafı ekle'));
    expect(find.textContaining('Deneme sınırına'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    api.uploadReply = {'success': true, 'id': 42};
    await attach(t);
    final wait = Completer<Object?>();
    api.reply = wait.future;
    await next(t, settle: false);
    await t.pump();
    expect(
        t.widget<FilledButton>(find.byKey(const Key('pro-primary'))).onPressed,
        isNull);
    wait.complete({'status': 'ok', 'user': pending.toJson()});
    await t.pumpAndSettle();
    expect(api.posts, 1);
    expect(api.form!['documentIds'], [42]);
    expect(api.form!['action'], 'become_pro');
    expect(find.text('İnceleme sürüyor'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('430dp pending read error, retry and approved state', (t) async {
    await open(t, u: pending, width: 430);
    api.readReply = ApiException('PRIVATE', statusCode: 503);
    await next(t);
    expect(find.textContaining('İşlem doğrulanamadı'), findsOneWidget);
    api.readReply = {'user': approved.toJson()};
    await next(t);
    expect(find.text('Başvurun onaylandı'), findsOneWidget);
    expect(api.posts, 0);
  });
  testWidgets('picker cancellation and session switch clear private form',
      (t) async {
    await open(t, picker: () async => null);
    await docs(t);
    await press(t, find.text('Kimlik fotoğrafı ekle'));
    expect(api.uploads, 0);
    auth.switchTo(const AuthUser(id: 7, role: 'CUSTOMER', displayName: 'Yeni'));
    await t.pumpAndSettle();
    expect(find.text('Kimliğini doğrula'), findsOneWidget);
    expect(
        t
            .widget<TextField>(find.widgetWithText(TextField, 'T.C. Kimlik No'))
            .controller!
            .text,
        isEmpty);
  });
  testWidgets(
      '409 handle conflict returns to profession and hides raw server text',
      (t) async {
    await open(t);
    await docs(t);
    await attach(t);
    api.reply =
        ApiException('PRIVATE', statusCode: 409, errorCode: 'HANDLE_TAKEN');
    await next(t);
    expect(find.text('Bu kullanıcı adı alınmış.'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
  });
  testWidgets('reject → fix → resubmit, no premature grants', (t) async {
    await open(t, u: denied);
    await next(t);
    await docs(t);
    await attach(t);
    await next(t);
    expect(find.text('İnceleme sürüyor'), findsOneWidget);
    expect(c.read(authControllerProvider).user!.isVerifiedMaster, isFalse);
  });
  testWidgets(
      'catalog empty search, Konya districts and prior identity on back',
      (t) async {
    await open(t);
    await identity(t);
    await next(t);
    await press(t, find.byTooltip('Meslek seç'));
    await t.enterText(find.widgetWithText(TextField, 'Meslek ara'), 'zzzzzz');
    await t.pumpAndSettle();
    expect(find.text('Eşleşme bulunamadı.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Meslek ara'), 'Mobilya');
    await t.pumpAndSettle();
    await press(t, find.text('Özel Mobilya & İç Mimari').last);
    await press(t, find.text('İl ve ilçe'));
    await press(t, find.text('Konya').last);
    await press(t, find.text('Meram'));
    await press(t, find.text('Seçimi kaydet'));
    expect(find.textContaining('Selçuklu, Meram'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Kimliğini doğrula'), findsOneWidget);
    final f =
        t.widget<TextField>(find.widgetWithText(TextField, 'T.C. Kimlik No'));
    expect(f.obscureText, isTrue);
    expect(f.controller!.text, good.tckn);
  });
  testWidgets('late picker cannot upload for another account', (t) async {
    final wait = Completer<String?>();
    await open(t, picker: () => wait.future);
    await docs(t);
    await press(t, find.text('Kimlik fotoğrafı ekle'), settle: false);
    await t.pump();
    auth.switchTo(const AuthUser(id: 7, role: 'CUSTOMER', displayName: 'Yeni'));
    wait.complete('other.jpg');
    await t.pumpAndSettle();
    expect(api.uploads, 0);
  });
  testWidgets('admin cannot view application form', (t) async {
    await open(t, u: customer.copyWith(role: 'ADMIN'));
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('uygun bir oturum'), findsOneWidget);
  });
  test('malformed success, missing id and unauthorized approval are rejected',
      () async {
    create();
    final ctrl = c.read(authControllerProvider.notifier);
    for (final u in [approved, pending.copyWith(role: 'CUSTOMER')]) {
      api.reply = {'status': 'ok', 'user': u.toJson()};
      await expectLater(ctrl.becomePro(good), throwsA(isA<ApiException>()));
    }
    api.reply = {'status': 'ok'};
    await expectLater(ctrl.becomePro(good), throwsA(isA<ApiException>()));
    expect(c.read(authControllerProvider).isPro, isFalse);
  });
  testWidgets('pending profile card opens review without another submission',
      (t) async {
    create(pending);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) =>
              const Scaffold(body: KycStatusCard(user: pending))),
      GoRoute(path: '/become-pro', builder: (_, __) => const BecomeProScreen()),
    ]);
    addTearDown(router.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await t.pumpAndSettle();
    await press(t, find.text('Başvurumu takip et'));
    expect(find.text('İnceleme sürüyor'), findsOneWidget);
    expect(api.posts, 0);
  });
  if (const bool.fromEnvironment('M2_RENDER')) {
    testWidgets('synthetic 126-130 local renders', (t) async {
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
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        await expectLater(find.byKey(surface),
            matchesGoldenFile('../../docs/kanit/ust150-m2/$n.png'));
      }

      await open(t);
      await identity(t);
      FocusManager.instance.primaryFocus?.unfocus();
      await shot(126);
      await next(t);
      await shot(127);
      await next(t);
      await attach(t);
      await shot(128);
      await next(t);
      await shot(129);
      api.readReply = {'user': denied.toJson()};
      await next(t);
      await shot(130);
    });
  }
}
