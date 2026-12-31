import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/moderation/report_repository.dart';
import 'package:ustanomi_flutter/features/moderation/report_sheet.dart';

class _Api extends Fake implements ApiClient {
  final calls = <String>[];
  final payloads = <Map<String, Object?>>[];
  Object? reply;
  @override
  Future<Object?> post(String path, Map<String, Object?> body) async {
    calls.add(path);
    payloads.add(body);
    final result = reply;
    if (result is Exception) throw result;
    return result;
  }
}

void main() {
  late _Api api;
  late ApiReportRepository repo;
  setUp(() {
    api = _Api();
    repo = ApiReportRepository(api);
  });

  test('strict reference validation before network', () async {
    for (final n in ['', '0', '-1', 'BG-01', 'bg-1x', '9007199254740992']) {
      await expectLater(repo.lookup(n), throwsA(isA<ApiException>()));
    }
    expect(api.calls, isEmpty);
    expect(Receipt.normalize(' bg-104 '), 'BG-104');
    expect(Receipt.normalize('104'), 'BG-104');
  });

  test('submission requires a positive server id and ok status', () async {
    for (final r in [
      null,
      {'message': 'OK'},
      {'status': 'ok', 'reportId': 0},
      {'status': 'error', 'reportId': 1},
      {'status': 'ok', 'reportId': '1'}
    ]) {
      api.reply = r;
      await expectLater(
          repo.report(
              targetType: 'JOB_REVIEW', targetId: '7', reasonCode: 'ABUSE'),
          throwsA(isA<ApiException>()));
    }
  });

  test('status must refer to the requested number and a known state', () async {
    for (final r in [
      {'status': 'ok', 'number': 'BG-3', 'state': 'PENDING'},
      {'status': 'ok', 'number': 'BG-2', 'state': 'DELETED'}
    ]) {
      api.reply = r;
      await expectLater(repo.lookup('2'), throwsA(isA<ApiException>()));
    }
    for (final item in {
      'PENDING': ReportState.pending,
      'ACTION_TAKEN': ReportState.actionTaken,
      'NO_ACTION': ReportState.noAction
    }.entries) {
      api.reply = {'status': 'ok', 'number': 'BG-2', 'state': item.key};
      expect(await repo.lookup('2'), item.value);
      expect(api.payloads.last, {'number': 'BG-2'});
    }
  });

  Future<void> open(WidgetTester tester, {double scale = 1}) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [reportRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showReportSheet(context,
                            targetType: 'TALENT_POST', targetId: '17'),
                        child: const Text('open')))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label,
      {bool settle = true}) async {
    final f = find.text(label);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('135 → 136 → private result → feed, small phone at 200%',
      (tester) async {
    await open(tester, scale: 2);
    await tap(tester, 'İzinsiz fotoğraf veya video');
    await tap(tester, 'Açıklama ekle');
    await tester.enterText(find.byType(TextField), '  örnek metin  ');
    api.reply = {'status': 'ok', 'reportId': 104};
    await tap(tester, 'Şikâyet et');
    expect(api.payloads.single, {
      'targetType': 'TALENT_POST',
      'targetId': 17,
      'reasonCode': 'INAPPROPRIATE',
      'details': 'örnek metin'
    });
    expect(find.text('Bildirimin alındı'), findsOneWidget);
    expect(find.text('Kullanıcıyı engelle'), findsNothing);
    await tap(tester, 'Bildirim kaydım');
    api.reply = {'status': 'ok', 'number': 'BG-104', 'state': 'ACTION_TAKEN'};
    await tap(tester, 'Durumu sorgula');
    expect(find.text(ReportState.actionTaken.label), findsOneWidget);
    expect(api.calls, [kReportPath, kReportStatusPath]);
    await tap(tester, 'Geri');
    await tap(tester, 'Akışa dön');
    expect(find.byType(ReportSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopen by number, 404 → retry, editing clears prior state',
      (tester) async {
    await open(tester);
    await tap(tester, 'Bildirim numarasıyla takip et');
    await tester.enterText(find.byType(TextField), '104');
    await tester.pump();
    api.reply = ApiException('PRIVATE', statusCode: 404);
    await tap(tester, 'Durumu sorgula');
    expect(find.text('Bildirim bulunamadı.'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    api.reply = {'status': 'ok', 'number': 'BG-104', 'state': 'NO_ACTION'};
    await tap(tester, 'Durumu sorgula');
    expect(find.text(ReportState.noAction.label), findsOneWidget);
    await tester.enterText(find.byType(TextField), '105');
    await tester.pump();
    expect(find.text(ReportState.noAction.label), findsNothing);
  });

  testWidgets('no false success, no repeat submit, duplicate keeps receipt',
      (tester) async {
    await open(tester);
    await tap(tester, 'Diğer');
    await tester.enterText(find.byType(TextField), 'a     b');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.enterText(find.byType(TextField), 'geçerli açıklama');
    await tester.pump();
    api.reply = ApiException('INTERNAL', statusCode: 429);
    await tap(tester, 'Şikâyet et');
    expect(find.textContaining('Çok fazla'), findsOneWidget);
    expect(find.textContaining('INTERNAL'), findsNothing);
    final pending = Completer<Object?>();
    api.reply = pending.future;
    await tap(tester, 'Şikâyet et', settle: false);
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    pending.complete({'status': 'ok', 'reportId': 77, 'duplicate': true});
    await tester.pumpAndSettle();
    expect(find.textContaining('mevcut bildirimin'), findsOneWidget);
    expect(api.calls.length, 2);
  });
}
