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

void main() {
  testWidgets('tabs map around the centre action, pill slides',
      (WidgetTester tester) async {
    int selected = 0;
    int actions = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildUstanomiTheme(),
      home: StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) => Scaffold(
          bottomNavigationBar: FloatingNavBar(
            items: _items,
            selectedIndex: selected,
            onSelect: (int i) => setState(() => selected = i),
            onAction: () => actions++,
          ),
        ),
      ),
    ));

    double pillLeft() => tester
        .widget<AnimatedPositioned>(find.byType(AnimatedPositioned))
        .left!;
    final double startLeft = pillLeft();

    await tester.tap(find.byTooltip('C'));
    await tester.pumpAndSettle();
    expect(selected, 2, reason: 'third tab sits right of the action button');
    expect(pillLeft(), greaterThan(startLeft));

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
}
