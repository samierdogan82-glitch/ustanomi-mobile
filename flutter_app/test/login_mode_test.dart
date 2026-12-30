import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';

/// Records JSON bodies; answers like csrf.php / send_otp.php.
class _RecordingServer implements HttpClientAdapter {
  final List<Map<String, Object?>> bodies = <Map<String, Object?>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.data is Map) {
      bodies.add((options.data as Map).cast<String, Object?>());
    }
    final Map<String, Object?> body = options.path.contains('csrf')
        ? <String, Object?>{'status': 'ok', 'csrf_token': 'tok'}
        : <String, Object?>{'status': 'ok', 'message': 'Kod gönderildi.'};
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('ApiAuthRepository.sendOtp', () {
    late _RecordingServer server;
    late ApiAuthRepository repo;
    setUp(() {
      server = _RecordingServer();
      repo = ApiAuthRepository(ApiClient(
          Dio(BaseOptions(baseUrl: 'https://example.invalid'))
            ..httpClientAdapter = server,
          store: MemorySessionStore()));
    });

    test('no job title -> purpose=login, no serviceTitle sent', () async {
      await repo.sendOtp(phone: '+905321234567', serviceTitle: '');
      final Map<String, Object?> body = server.bodies.single;
      expect(body['purpose'], 'login');
      expect(body.containsKey('serviceTitle'), isFalse);
    });

    test(
        'OTP rejects non-mobile numbers before network and posts canonical domestic input',
        () async {
      await expectLater(repo.sendOtp(phone: '+15551234567', serviceTitle: ''),
          throwsA(isA<ApiException>()));
      await expectLater(
          repo.verifyOtp(
              phone: '+902121234567', code: '123456', ageConfirmed: true),
          throwsA(isA<ApiException>()));
      expect(server.bodies, isEmpty);
      await repo.sendOtp(phone: '0(532) 123-45-67', serviceTitle: '');
      expect(server.bodies.single['phone'], '+905321234567');
    });
    test('quote flow keeps sending the title, no purpose', () async {
      await repo.sendOtp(phone: '+905321234567', serviceTitle: 'Boya');
      final Map<String, Object?> body = server.bodies.single;
      expect(body['serviceTitle'], 'Boya');
      expect(body.containsKey('purpose'), isFalse);
    });
  });

  group('AuthController login mode (demo)', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer(overrides: [
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        ]));
    tearDown(() => c.dispose());

    test('phone only: code, then signed in without a lead', () async {
      final AuthController ctl = c.read(authControllerProvider.notifier);
      await ctl.requestCode(rawPhone: '0532 123 45 67');
      expect(c.read(authControllerProvider).step, OtpStep.enterCode);
      expect(c.read(authControllerProvider).error, isNull);

      await ctl.verify(kDemoOtp, ageConfirmed: true);
      final AuthState s = c.read(authControllerProvider);
      expect(s.isLoggedIn, isTrue);
      expect(s.leadId, 0);
    });

    test('a too-short title is still refused in the quote flow', () async {
      await c
          .read(authControllerProvider.notifier)
          .requestCode(rawPhone: '0532 123 45 67', serviceTitle: 'ab');
      expect(c.read(authControllerProvider).step, OtpStep.enterPhone);
      expect(c.read(authControllerProvider).error, contains('en az 3'));
    });
  });

  group('login screen layout', () {
    Widget app({String? title}) => ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          ],
          child: MaterialApp(home: OtpLoginScreen(initialServiceTitle: title)),
        );

    testWidgets('sign-in: phone only, no job title field',
        (WidgetTester tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text(kLoginHeading), findsOneWidget);
      expect(find.text('Ne yaptırmak istiyorsunuz?'), findsNothing);
      expect(find.text('TR +90 '), findsOneWidget);

      await tester.enterText(find.byType(TextField), '532 123 45 67');
      await tester.tap(find.text('Kodu gönder'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Telefonunu doğrula'), findsOneWidget);
    });

    testWidgets('"Hesap oluştur" switches to the sign-up wording',
        (WidgetTester tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Hesap oluştur'));
      await tester.tap(find.text('Hesap oluştur'));
      await tester.pumpAndSettle();
      expect(find.text(kSignUpHeading), findsOneWidget);
      expect(find.text('Giriş yap'), findsWidgets); // the way back
    });

    testWidgets('quote flow keeps the job title field',
        (WidgetTester tester) async {
      await tester.pumpWidget(app(title: 'Banyo tesisatı'));
      await tester.pumpAndSettle();
      expect(find.text('Ne yaptırmak istiyorsunuz?'), findsOneWidget);
      expect(find.text('Kod gönder'), findsOneWidget);
      expect(find.text('Hesap oluştur'), findsNothing);
    });
  });
}
