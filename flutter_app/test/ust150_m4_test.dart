import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile_screen.dart';

const example = PayoutProfileDraft(
    legalName: 'Örnek   Usta',
    taxId: '123 456 7890',
    iban: 'TR330006100519786457841326');
const accepted = <String, Object?>{
  'legalName': 'Örnek Usta',
  'ibanMasked': 'TR33******************1326',
  'ibanLast4': '1326',
  'provider': 'PAYTR',
  'status': 'ACTIVE',
  'ready': true,
};

class PaymentApi extends Fake implements ApiClient {
  Map<String, Object?> profile = accepted;
  bool offline = false;
  final writes = <Map<String, Object?>>[];
  @override
  Future<Object?> get(String path, {Map<String, Object?>? query}) async {
    expect(path, kPayoutProfilePath);
    return {'status': 'ok', 'profile': profile};
  }

  @override
  Future<Object?> post(String path, Map<String, Object?> body) async {
    writes.add(body);
    if (offline) throw ApiException('private-detail', statusCode: 503);
    return get(path);
  }
}

class ProAccount extends AuthController {
  @override
  AuthState build() => const AuthState(
      step: OtpStep.verified,
      user: AuthUser(
          id: 11,
          role: 'MASTER',
          displayName: 'Deneme',
          isVerifiedMaster: true));
}

void main() {
  late PaymentApi api;
  late ApiPayoutProfileRepository repo;
  setUp(() {
    api = PaymentApi();
    repo = ApiPayoutProfileRepository(api);
  });
  if (const bool.fromEnvironment('M4_PROFILE_REPLAY')) {
    test('131 replay temporary PHP envelopes through real ApiClient decoder',
        () async {
      final raw = jsonDecode(
          await File(Platform.environment['M4_PROFILE_SAMPLE']!)
              .readAsString()) as Map<String, dynamic>;
      Map<String, Object?> decode(String name) {
        final record = raw[name] as List<Object?>;
        final response =
            ApiClient.unwrapEnvelope(record[1], record[0] as int) as Map;
        return (response['profile'] as Map).cast<String, Object?>();
      }

      api.profile = decode('accepted');
      expect((await repo.load())!.isReady, isTrue);
      api.profile = decode('changed');
      final pending = await repo.load();
      expect(pending!.status, PayoutStatus.providerPending);
      expect(pending.isReady, isFalse);
      expect(
          () => decode('locked'),
          throwsA(isA<ApiException>()
              .having((e) => e.statusCode, 'HTTP', 409)
              .having((e) => e.errorCode, 'reason', 'PAYOUT_CHANGE_LOCKED')));
    });
  }
  test('131 reject non-numeric tax input before sending', () async {
    for (final value in ['X1234567890', '1234567890!', '1234-567890']) {
      final wrong = PayoutProfileDraft(
          legalName: example.legalName, taxId: value, iban: example.iban);
      expect(wrong.validate(), contains('taxId'));
      await expectLater(repo.save(wrong), throwsA(isA<ApiException>()));
    }
    expect(api.writes, isEmpty);
    expect(example.normalizedTaxId, '1234567890');
  });
  test('131 no success on conflicting owner even with correct last four',
      () async {
    api.profile = {...accepted, 'legalName': 'Başka Usta'};
    await expectLater(repo.save(example), throwsA(isA<ApiException>()));
    api.profile = accepted;
    expect((await repo.save(example)).isReady, isTrue);
    expect(api.writes.last, example.toJson());
  });
  test('131 inconsistent readiness and wrongly typed mask rejected', () async {
    for (final delta in <Map<String, Object?>>[
      {'ready': false},
      {'ready': 'true'},
      {'status': 'PROVIDER_PENDING'},
      {'ibanLast4': 1326},
    ]) {
      api.profile = {...accepted, ...delta};
      await expectLater(repo.load(), throwsA(isA<ApiException>()));
    }
    api.profile = {...accepted, 'ready': false, 'status': 'PROVIDER_PENDING'};
    expect((await repo.load())!.isReady, isFalse);
  });
  testWidgets(
      '131 temporary failure keeps form until confirmed and retries the same values',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith(ProAccount.new),
      payoutProfileRepositoryProvider.overrideWithValue(repo),
    ], child: const MaterialApp(home: PayoutProfileScreen())));
    await t.pumpAndSettle();
    final iban = find.widgetWithText(TextField, 'IBAN');
    final tax = find.widgetWithText(TextField, 'T.C. Kimlik No veya Vergi No');
    await t.enterText(iban, example.iban);
    await t.enterText(tax, example.taxId);
    api.offline = true;
    await t.tap(find.text('Kaydet'));
    await t.pumpAndSettle();
    expect(find.textContaining('Kayıt doğrulanamadı'), findsOneWidget);
    expect(find.textContaining('private-detail'), findsNothing);
    expect(t.widget<TextField>(iban).controller!.text, example.iban);
    expect(t.widget<TextField>(tax).obscureText, isTrue);
    api.offline = false;
    await t.tap(find.text('Kaydet'));
    await t.pumpAndSettle();
    expect(api.writes, [example.toJson(), example.toJson()]);
    expect(t.widget<TextField>(iban).controller!.text, isEmpty);
    expect(t.widget<TextField>(tax).controller!.text, isEmpty);
    expect(find.text('Ödeme bilgileri kaydedildi.'), findsOneWidget);
  });
}
