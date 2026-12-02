import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';

Widget _host(Widget child) => MaterialApp(
    theme: buildUstanomiTheme(), home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('a status is shown with an icon, never by colour alone',
      (WidgetTester tester) async {
    await tester.pumpWidget(
        _host(const StatusChip('Güvenli havuzda', tone: StatusTone.info)));
    expect(find.text('Güvenli havuzda'), findsOneWidget);
    expect(find.byIcon(StatusTone.info.icon), findsOneWidget);
  });

  testWidgets('empty state offers the next step', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_host(EmptyState(
      icon: Icons.assignment_outlined,
      title: 'Henüz talebiniz yok.',
      message: 'Ne yaptırmak istediğini yaz.',
      actionLabel: 'Talep oluştur',
      onAction: () => taps++,
    )));
    expect(find.text('Ne yaptırmak istediğini yaz.'), findsOneWidget);
    await tester.tap(find.text('Talep oluştur'));
    expect(taps, 1);
  });

  test('one action colour: the theme primary is the brand amber', () {
    final ThemeData t = buildUstanomiTheme();
    expect(t.colorScheme.primary, UstanomiTokens.accentAmber);
    expect(t.colorScheme.onPrimary, UstanomiTokens.bgPrimary);
    expect(t.tabBarTheme.indicatorColor, UstanomiTokens.accentAmber);
  });
}
