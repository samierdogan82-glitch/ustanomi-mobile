import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/floating_nav.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/app/ui_kit.dart';

ThemeData _theme([Brightness b = Brightness.light]) =>
    buildUstanomiTheme(brightness: b);

void main() {
  testWidgets('the top bar goes back with an arrow, not a home icon',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: _theme(),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          appBar: const AppTopBar(title: 'Talepler', showBack: false),
          body: AppButton('Aç',
              onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppTopBar(
                          title: 'Teklifler',
                          actions: <Widget>[
                            AppIconButton(Icons.tune_rounded,
                                tooltip: 'Filtrele', onPressed: () {}),
                          ],
                        ),
                      ),
                    ),
                  )),
        ),
      ),
    ));
    expect(find.byTooltip('Geri'), findsNothing, reason: 'a tab root');

    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    expect(find.text('Teklifler'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(tester.getSize(find.byTooltip('Filtrele')).shortestSide,
        greaterThanOrEqualTo(48));

    await tester.tap(find.byTooltip('Geri'));
    await tester.pumpAndSettle();
    expect(find.text('Talepler'), findsOneWidget);
    expect(find.text('Teklifler'), findsNothing);
  });

  testWidgets('tabs: three share the width, more scroll; taps switch',
      (WidgetTester tester) async {
    Widget host(List<String> labels) => MaterialApp(
          theme: _theme(),
          home: DefaultTabController(
            length: labels.length,
            child: Scaffold(
              appBar: AppTopBar(
                  title: 'Keşfet', showBack: false, bottom: AppTabs(labels)),
              body: TabBarView(children: <Widget>[
                for (final String l in labels) Center(child: Text('gövde $l')),
              ]),
            ),
          ),
        );

    await tester.pumpWidget(host(<String>['Kategoriler', 'Uzmanlar', 'Hızlı']));
    expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, isFalse);
    expect(tester.getSize(find.byType(Tab).first).height,
        greaterThanOrEqualTo(46));
    await tester.tap(find.text('Uzmanlar'));
    await tester.pumpAndSettle();
    expect(find.text('gövde Uzmanlar'), findsOneWidget);

    await tester.pumpWidget(
        host(<String>['Video', 'Fotoğraf', 'Kaydedilen', 'Değerlendirme']));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, isTrue);
  });

  testWidgets('a cover without an image is a themed tile, not a dark box',
      (WidgetTester tester) async {
    for (final Brightness b in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
        theme: _theme(b),
        home: const Scaffold(
          body: Center(
            child: CoverImage(
                url: null,
                width: 84,
                height: 84,
                icon: Icons.handyman_rounded,
                semanticLabel: 'Mutfak dolabı'),
          ),
        ),
      ));
      await tester.pumpAndSettle(); // the theme change animates
      expect(tester.getSize(find.byType(CoverImage)), const Size(84, 84));
      expect(find.byIcon(Icons.handyman_rounded), findsOneWidget);
      final UstanomiColors c =
          b == Brightness.light ? UstanomiColors.light : UstanomiColors.dark;
      expect(
          tester
              .widget<ColoredBox>(find.descendant(
                  of: find.byType(CoverImage),
                  matching: find.byType(ColoredBox)))
              .color,
          c.bgElevated);
      expect(find.bySemanticsLabel('Mutfak dolabı'), findsOneWidget);
    }
  });

  testWidgets('a cover keeps its aspect ratio', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: _theme(),
      home: const Scaffold(
        body: SizedBox(
            width: 320, child: CoverImage(url: '', aspectRatio: 16 / 9)),
      ),
    ));
    expect(tester.getSize(find.byType(CoverImage)), const Size(320, 180));
  });

  testWidgets('a nav tab carries its unread count, in words too',
      (WidgetTester tester) async {
    const List<FloatingNavItem> items = <FloatingNavItem>[
      FloatingNavItem(
          icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Akış'),
      FloatingNavItem(
          icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
      FloatingNavItem(
          icon: Icons.mail_outline,
          selectedIcon: Icons.mail,
          label: 'Mesajlar',
          badge: 3),
      FloatingNavItem(
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          label: 'Profil'),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: _theme(),
      home: Scaffold(
        bottomNavigationBar: FloatingNavBar(
            items: items, selectedIndex: 0, onSelect: (_) {}, onAction: () {}),
      ),
    ));
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Mesajlar, 3 yeni'), findsOneWidget);
    expect(find.bySemanticsLabel('Profil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
