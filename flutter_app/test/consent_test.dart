import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';
import 'package:ustanomi_flutter/features/legal/consent_widgets.dart';
import 'package:ustanomi_flutter/features/legal/legal_texts.dart';

/// Server double that records every JSON body and answers like verify_otp.php
/// / me.php would after a successful consent.
class _RecordingServer implements HttpClientAdapter {
  final List<Map<String, Object?>> bodies = <Map<String, Object?>>[];
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    if (options.data is Map) {
      bodies.add((options.data as Map).cast<String, Object?>());
    }
    Map<String, Object?> body;
    if (options.path.contains('csrf')) {
      body = <String, Object?>{'status': 'ok', 'csrf_token': 'tok'};
    } else if (options.path.contains('verify_otp')) {
      body = <String, Object?>{
        'leadId': 7,
        'verified': true,
        'userId': 3,
        'role': 'CUSTOMER',
        'fullName': 'Müşteri 4567',
        'needsConsent': false,
        'message': 'ok',
      };
    } else {
      body = <String, Object?>{
        'status': 'ok',
        'user': <String, Object?>{
          'id': 3,
          'fullName': 'Müşteri 4567',
          'role': 'CUSTOMER',
          'needsConsent': false,
        },
      };
    }
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

/// Repository double counting how often the server would have been asked.
class _CountingRepo extends DemoAuthRepository {
  int verifyCalls = 0;
  bool? lastAgeConfirmed;
  String? lastVersion;

  @override
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = kLegalVersion,
    String? birthDate,
  }) {
    verifyCalls++;
    lastAgeConfirmed = ageConfirmed;
    lastVersion = termsVersion;
    return super.verifyOtp(
        phone: phone,
        code: code,
        serviceTitle: serviceTitle,
        ageConfirmed: ageConfirmed,
        termsVersion: termsVersion,
        birthDate: birthDate);
  }
}

/// A saved demo session whose account has not accepted the current texts.
Future<MemorySessionStore> _storeNeedingConsent() async {
  final MemorySessionStore store = MemorySessionStore();
  await store.write(
      'auth.user',
      jsonEncode(<String, Object?>{
        ...const AuthUser(
                id: 1, displayName: 'Siz', role: 'CUSTOMER', needsConsent: true)
            .toJson(),
        'phone': '+905321234567',
        'leadId': 1,
      }));
  return store;
}

void main() {
  group('AuthUser.needsConsent', () {
    test('round-trips through JSON and defaults to false', () {
      expect(
          AuthUser.fromJson(<String, Object?>{'id': 1}).needsConsent, isFalse);
      final AuthUser u = AuthUser.fromJson(
          <String, Object?>{'id': 1, 'fullName': 'A', 'needsConsent': true});
      expect(u.needsConsent, isTrue);
      expect(AuthUser.fromJson(u.toJson()).needsConsent, isTrue);
      expect(u.copyWith(needsConsent: false).needsConsent, isFalse);
    });

    test('kLegalVersion is a date with an optional same-day revision', () {
      expect(RegExp(r'^\d{4}-\d{2}-\d{2}(?:\.\d+)?$').hasMatch(kLegalVersion),
          isTrue);
    });
  });

  group('DemoAuthRepository consent gate', () {
    final DemoAuthRepository repo = DemoAuthRepository();

    test('refuses without the 18+ confirmation', () {
      expect(
        () => repo.verifyOtp(
            phone: '+905321234567', code: kDemoOtp, ageConfirmed: false),
        throwsA(isA<ApiException>()
            .having(
                (ApiException e) => e.errorCode, 'code', kErrorConsentRequired)
            .having((ApiException e) => e.statusCode, 'status', 400)),
      );
    });

    test('refuses a stale terms version', () {
      expect(
        () => repo.verifyOtp(
            phone: '+905321234567',
            code: kDemoOtp,
            ageConfirmed: true,
            termsVersion: '2020-01-01'),
        throwsA(isA<ApiException>().having(
            (ApiException e) => e.message, 'message', kConsentVersionMessage)),
      );
    });

    test('refuses a minor, accepts an adult', () async {
      expect(
        () => repo.verifyOtp(
            phone: '+905321234567',
            code: kDemoOtp,
            ageConfirmed: true,
            birthDate: '2015-01-01'),
        throwsA(isA<ApiException>().having(
            (ApiException e) => e.message, 'message', kConsentUnderageMessage)),
      );
      // Quote flow (with a job title): the demo opens a lead like the server.
      final OtpVerification v = await repo.verifyOtp(
          phone: '+905321234567',
          code: kDemoOtp,
          serviceTitle: 'Boya',
          ageConfirmed: true,
          birthDate: '1990-06-06');
      expect(v.leadId, 1);
      expect(v.user?.needsConsent, isFalse);
    });

    test('isAdultBirthDate: 18th birthday counts, the day before does not', () {
      final DateTime today = DateTime(2026, 11, 29);
      expect(DemoAuthRepository.isAdultBirthDate('2008-11-29', today: today),
          isTrue);
      expect(DemoAuthRepository.isAdultBirthDate('2008-11-30', today: today),
          isFalse);
      expect(DemoAuthRepository.isAdultBirthDate('garbage', today: today),
          isFalse);
    });

    test('acceptTerms clears needsConsent', () async {
      final AuthUser u = await repo.acceptTerms();
      expect(u.needsConsent, isFalse);
      expect(() => repo.acceptTerms(termsVersion: '2020-01-01'),
          throwsA(isA<ApiException>()));
    });
  });

  group('ApiAuthRepository payload', () {
    late _RecordingServer server;
    late ApiAuthRepository repo;

    setUp(() {
      server = _RecordingServer();
      repo = ApiAuthRepository(ApiClient(
          Dio(BaseOptions(baseUrl: 'https://example.invalid'))
            ..httpClientAdapter = server,
          store: MemorySessionStore()));
    });

    test('verify_otp carries ageConfirmed and termsVersion', () async {
      final OtpVerification v = await repo.verifyOtp(
          phone: '+905321234567',
          code: '123456',
          serviceTitle: 'Boya',
          ageConfirmed: true,
          birthDate: '1990-01-01');
      final Map<String, Object?> body = server.bodies.single;
      expect(body['ageConfirmed'], isTrue);
      expect(body['termsVersion'], kLegalVersion);
      expect(body['birthDate'], '1990-01-01');
      expect(body['otp'], '123456');
      expect(v.leadId, 7);
      expect(v.user?.needsConsent, isFalse);
    });

    test('birthDate is omitted when unknown', () async {
      await repo.verifyOtp(
          phone: '+905321234567', code: '123456', ageConfirmed: true);
      expect(server.bodies.single.containsKey('birthDate'), isFalse);
    });

    test('acceptTerms posts action=accept_terms to me.php', () async {
      final AuthUser u = await repo.acceptTerms();
      expect(server.paths.last, kMePath);
      expect(server.bodies.single, <String, Object?>{
        'action': 'accept_terms',
        'termsVersion': kLegalVersion
      });
      expect(u.needsConsent, isFalse);
    });
  });

  group('AuthController', () {
    test('verify without the checkbox never reaches the server', () async {
      final _CountingRepo repo = _CountingRepo();
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '5321234567', serviceTitle: 'Boya');

      await ctl.verify(kDemoOtp);
      expect(repo.verifyCalls, 0);
      expect(c.read(authControllerProvider).error, kConsentAgeMessage);
      expect(c.read(authControllerProvider).isLoggedIn, isFalse);

      await ctl.verify(kDemoOtp, ageConfirmed: true);
      expect(repo.verifyCalls, 1);
      expect(repo.lastAgeConfirmed, isTrue);
      expect(repo.lastVersion, kLegalVersion);
      expect(c.read(authControllerProvider).isLoggedIn, isTrue);
      expect(c.read(authControllerProvider).needsConsent, isFalse);
    });

    test('demo re-consent: restored account needs consent until accepted',
        () async {
      final MemorySessionStore store = await _storeNeedingConsent();
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      ]);
      addTearDown(c.dispose);
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.restore();
      expect(c.read(authControllerProvider).isLoggedIn, isTrue);
      expect(c.read(authControllerProvider).needsConsent, isTrue);

      await ctl.acceptTerms();
      expect(c.read(authControllerProvider).needsConsent, isFalse);
      final Map<String, Object?> saved =
          (jsonDecode((await store.read('auth.user'))!) as Map)
              .cast<String, Object?>();
      expect(saved['needsConsent'], isFalse);
      expect(saved['phone'], '+905321234567');
    });

    test('a visitor never needs consent', () {
      expect(const AuthState().needsConsent, isFalse);
    });
  });

  group('OTP code step', () {
    Future<void> openCodeStep(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        ],
        child: const MaterialApp(
            home: OtpLoginScreen(initialServiceTitle: 'Banyo tesisatı')),
      ));
      await tester.enterText(find.byType(TextField).at(1), '532 123 45 67');
      await tester.tap(find.text('Kod gönder'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Telefonunu doğrula'), findsOneWidget);
    }

    FilledButton verifyButton(WidgetTester tester) => tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Doğrula'));

    testWidgets('"Doğrula" is disabled until the consent box is ticked',
        (WidgetTester tester) async {
      await openCodeStep(tester);
      expect(find.byKey(const Key('consent-checkbox')), findsOneWidget);
      expect(find.textContaining('18 yaşından büyüğüm'), findsOneWidget);
      expect(find.text('Kullanım Koşulları'), findsOneWidget);
      expect(find.text('KVKK Aydınlatma Metni\'ni'), findsOneWidget);
      expect(verifyButton(tester).onPressed, isNull);

      // A full code does not auto-submit while the box is empty.
      await tester.enterText(find.byType(TextField), kDemoOtp);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text('Telefonunu doğrula'), findsOneWidget);

      await tester.tap(find.byKey(const Key('consent-checkbox')));
      await tester.pump();
      expect(verifyButton(tester).onPressed, isNotNull);
      expect(
          tester
              .widget<Checkbox>(find.byKey(const Key('consent-checkbox')))
              .value,
          isTrue);
    });

    testWidgets('tapping the statement text toggles the box',
        (WidgetTester tester) async {
      await openCodeStep(tester);
      await tester.tap(find.text('okudum, kabul ediyorum'));
      await tester.pump();
      expect(verifyButton(tester).onPressed, isNotNull);
    });
  });

  group('re-consent sheet', () {
    testWidgets('"Kabul ediyorum" waits for the box, then records the consent',
        (WidgetTester tester) async {
      final MemorySessionStore store = await _storeNeedingConsent();
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      ]);
      addTearDown(c.dispose);
      await c.read(authControllerProvider.notifier).restore();
      expect(c.read(authControllerProvider).needsConsent, isTrue);

      bool? result;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext ctx) => TextButton(
                onPressed: () async => result = await showReconsentSheet(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Koşullar güncellendi'), findsOneWidget);

      FilledButton accept() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Kabul ediyorum'));
      expect(accept().onPressed, isNull);

      await tester.tap(find.byKey(const Key('consent-checkbox')));
      await tester.pump();
      expect(accept().onPressed, isNotNull);

      await tester.tap(find.text('Kabul ediyorum'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Koşullar güncellendi'), findsNothing);
      expect(result, isTrue);
      expect(c.read(authControllerProvider).needsConsent, isFalse);
    });

    testWidgets(
        'server publishes a newer legal version than this build: update, no accept',
        (WidgetTester tester) async {
      final MemorySessionStore store = MemorySessionStore();
      await store.write(
          'auth.user',
          jsonEncode(<String, Object?>{
            ...const AuthUser(
                    id: 1,
                    displayName: 'Siz',
                    role: 'CUSTOMER',
                    needsConsent: true,
                    serverTermsVersion: '2099-01-01')
                .toJson(),
            'phone': '+905321234567',
            'leadId': 1,
          }));
      final ProviderContainer c = ProviderContainer(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      ]);
      addTearDown(c.dispose);
      await c.read(authControllerProvider.notifier).restore();
      expect(c.read(authControllerProvider).user?.appOutdatedForLegal, isTrue);

      await tester.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: Scaffold(body: ReconsentSheet()))));
      await tester.pump();
      expect(find.text('Uygulamayı güncelleyin'), findsOneWidget);
      expect(find.text('Kabul ediyorum'), findsNothing,
          reason: 'accepting an old text cannot succeed');
      expect(find.byKey(const Key('consent-checkbox')), findsNothing);
      expect(find.text('Kabul etmiyorum, çıkış yap'), findsOneWidget);
    });

    testWidgets(
        'real app: a restored account that needs consent sees the sheet',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final MemorySessionStore store = await _storeNeedingConsent();

      await tester.pumpWidget(ProviderScope(
        overrides: [sessionStoreProvider.overrideWithValue(store)],
        child: const UstanomiApp(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // restore splash
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Koşullar güncellendi'), findsOneWidget);
      await tester.tap(find.byKey(const Key('consent-checkbox')));
      await tester.pump();
      await tester.tap(find.text('Kabul ediyorum'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Koşullar güncellendi'), findsNothing);
    });

    testWidgets(
        'UST-150 004 MembershipConsentSheet keeps marketing independent',
        (WidgetTester tester) async {
      bool? completed;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext ctx) => TextButton(
              onPressed: () async =>
                  completed = await showMembershipConsentSheet(ctx),
              child: const Text('open004'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open004'));
      await tester.pumpAndSettle();

      expect(find.text('Üyelik koşulları'), findsOneWidget);
      FilledButton cta() => tester.widget<FilledButton>(
          find.byKey(const Key('membership-complete-cta')));
      expect(cta().onPressed, isNull);

      await tester.tap(find.byKey(const Key('membership-terms-checkbox')));
      await tester.pump();
      expect(cta().onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('membership-complete-cta')));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });
  });
}
