import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/floating_nav.dart';
import 'package:ustanomi_flutter/app/theme.dart';

const List<FloatingNavItem> _items = <FloatingNavItem>[
  FloatingNavItem(
      icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'A'),
  FloatingNavItem(icon: Icons.search, selectedIcon: Icons.search, label: 'B'),
  FloatingNavItem(icon: Icons.list_alt, selectedIcon: Icons.list, label: 'C'),
  FloatingNavItem(
      icon: Icons.person_outline, selectedIcon: Icons.person, label: 'D'),
];

Widget _app(
  Brightness brightness, {
  required int selected,
  ValueChanged<int>? onSelect,
  VoidCallback? onAction,
}) =>
    MaterialApp(
      theme: buildUstanomiTheme(brightness: brightness),
      home: Scaffold(
        bottomNavigationBar: FloatingNavBar(
          items: _items,
          selectedIndex: selected,
          onSelect: onSelect ?? (int _) {},
          onAction: onAction ?? () {},
        ),
      ),
    );

void main() {
  testWidgets('tabs map around the centre action', (WidgetTester tester) async {
    int selected = 0;
    int actions = 0;
    await tester.pumpWidget(StatefulBuilder(
      builder: (BuildContext context, StateSetter setState) => _app(
        Brightness.dark,
        selected: selected,
        onSelect: (int i) => setState(() => selected = i),
        onAction: () => actions++,
      ),
    ));

    await tester.tap(find.byTooltip('C'));
    await tester.pumpAndSettle();
    expect(selected, 2, reason: 'third tab sits right of the action button');

    await tester.tap(find.byTooltip('D'));
    await tester.pumpAndSettle();
    expect(selected, 3);

    await tester.tap(find.byTooltip('Video paylaş'));
    await tester.pumpAndSettle();
    expect(actions, 1);
    expect(selected, 3, reason: 'the action button is not a tab');

    expect(find.byIcon(Icons.person), findsOneWidget); // filled when selected
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
  });

  testWidgets('a flat bar: edge to edge, on the bottom edge, no sliding pill',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Brightness.dark, selected: 0));

    final Rect bar = tester.getRect(find.byKey(const Key('nav-bar')));
    expect(bar.left, 0);
    expect(bar.right, 390);
    expect(bar.bottom, 844, reason: 'no gap under the bar');
    expect(bar.height, FloatingNavBar.height);
    expect(find.byType(AnimatedPositioned), findsNothing);
    // Every tab is a full-height slot, well over the 48 px touch minimum.
    final Size tab = tester.getSize(find.byTooltip('A'));
    expect(tab.width, greaterThanOrEqualTo(48));
    expect(tab.height, greaterThanOrEqualTo(48));
  });

  testWidgets('the bar takes its colours from the theme',
      (WidgetTester tester) async {
    for (final (Brightness b, UstanomiColors c)
        in <(Brightness, UstanomiColors)>[
      (Brightness.dark, UstanomiColors.dark),
      (Brightness.light, UstanomiColors.light),
    ]) {
      await tester.pumpWidget(_app(b, selected: 0));
      await tester.pumpAndSettle();
      final Material surface =
          tester.widget<Material>(find.byKey(const Key('nav-bar')));
      expect(surface.color, c.bgSurface, reason: '$b surface');
      expect(tester.widget<Icon>(find.byIcon(Icons.home)).color, c.amberText,
          reason: '$b selected tab');
      expect(tester.widget<Icon>(find.byIcon(Icons.search)).color, c.textMuted,
          reason: '$b other tabs');
    }
  });
}
