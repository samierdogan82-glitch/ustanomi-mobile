import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/moderation/report_repository.dart';
import 'package:ustanomi_flutter/features/moderation/report_sheet.dart';

void main() {
  test('reasons match moderation_reports.reason_code enum', () {
    expect(kReportReasons.keys.toSet(), <String>{
      'SPAM',
      'FRAUD',
      'ABUSE',
      'OFF_PLATFORM_PAYMENT',
      'INAPPROPRIATE',
      'OTHER',
    });
  });

  testWidgets('pick a reason and send; OTHER needs a description',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final DemoReportRepository repo = DemoReportRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [reportRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => showReportSheet(context,
                  targetType: 'TALENT_POST', targetId: '42'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final Finder send = find.widgetWithText(FilledButton, 'Şikâyet et');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.text('Diğer'));
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Sahte hesap');
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNotNull);

    await tester.tap(find.text('Uygulama dışında ödeme istiyor'));
    await tester.pump();
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repo.sent, <String>['TALENT_POST:42:OFF_PLATFORM_PAYMENT']);
    expect(find.textContaining('gönderilmedi.'), findsOneWidget);
  });
}
