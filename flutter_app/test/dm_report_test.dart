import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/moderation/report_repository.dart';

void main() {
  test('demo report repository accepts DM_MESSAGE, rejects unknown types',
      () async {
    final DemoReportRepository repo = DemoReportRepository();
    expect(kReportableTypes, contains('DM_MESSAGE'));
    final Receipt msg = await repo.report(
        targetType: 'DM_MESSAGE', targetId: '3', reasonCode: 'ABUSE');
    expect(msg.number, 'BG-1');
    expect(repo.sent, <String>['DM_MESSAGE:3:ABUSE']);
    expect(
      () => repo.report(
          targetType: 'LIVE_STREAM', targetId: '1', reasonCode: 'SPAM'),
      throwsA(isA<ApiException>()),
    );
  });

  Future<DemoReportRepository> pumpChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final DemoReportRepository reports = DemoReportRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        messagesRepositoryProvider.overrideWithValue(DemoMessagesRepository()),
        reportRepositoryProvider.overrideWithValue(reports),
      ],
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-2', pollInterval: null)),
    ));
    await tester.pumpAndSettle();
    return reports;
  }

  testWidgets('long-press on the other party\'s message reports it as DM',
      (WidgetTester tester) async {
    final DemoReportRepository reports = await pumpChat(tester);

    // Demo thread: id 3 is from Mehmet Kaya (not mine).
    await tester
        .longPress(find.text('Evet, sigortalar ve kaçak akım rölesi dahil.'));
    await tester.pumpAndSettle();
    final Finder tile = find.widgetWithText(ListTile, 'Şikâyet et');
    expect(tile, findsOneWidget);
    expect(find.text('Spam, taciz veya uygunsuz içerik'), findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Bu içeriği neden bildiriyorsun?'), findsOneWidget);

    await tester.tap(find.text('Taciz ya da uygunsuz içerik'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Şikâyet et'));
    await tester.pumpAndSettle();

    expect(reports.sent, <String>['DM_MESSAGE:3:ABUSE']);
    expect(find.text('Örnek bildirim'), findsOneWidget);
    expect(find.text('Şikâyetiniz alındı.'), findsNothing);
    expect(find.text('Bu içeriği neden bildiriyorsun?'), findsNothing);
  });

  testWidgets('long-press on my own message offers nothing',
      (WidgetTester tester) async {
    final DemoReportRepository reports = await pumpChat(tester);

    await tester.longPress(find.text('Malzeme dahil mi?'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Şikâyet et'), findsNothing);
    expect(reports.sent, isEmpty);
  });
}
