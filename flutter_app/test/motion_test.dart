import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/motion.dart';
import 'package:ustanomi_flutter/app/theme.dart';

Widget _app(Widget child, {bool reduce = false}) => MaterialApp(
      theme: buildUstanomiTheme(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

double _opacity(WidgetTester t) =>
    t.widget<Opacity>(find.byType(Opacity).first).opacity;

void main() {
  testWidgets('EntranceAnimation fades in, later items wait their turn',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(const Column(children: <Widget>[
      EntranceAnimation(index: 0, child: Text('a')),
      EntranceAnimation(index: 3, child: Text('b')),
    ])));
    expect(tester.widgetList<Opacity>(find.byType(Opacity)).first.opacity, 0);
    await tester.pump(const Duration(milliseconds: 100));
    final List<Opacity> mid =
        tester.widgetList<Opacity>(find.byType(Opacity)).toList();
    expect(mid[0].opacity, greaterThan(0));
    expect(mid[1].opacity, 0); // still inside its 3 x 45 ms delay
    await tester.pumpAndSettle();
    expect(
        tester
            .widgetList<Opacity>(find.byType(Opacity))
            .every((Opacity o) => o.opacity == 1),
        isTrue);
  });

  testWidgets('reduce motion shows content immediately',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(
        const EntranceAnimation(index: 5, child: Text('x')),
        reduce: true));
    await tester.pump();
    expect(_opacity(tester), 1);
  });

  testWidgets('Pressable shrinks while pressed and restores',
      (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(_app(Pressable(
      child: FilledButton(onPressed: () => taps++, child: const Text('Bas')),
    )));
    final TestGesture g =
        await tester.startGesture(tester.getCenter(find.text('Bas')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.96);
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    expect(taps, 1, reason: 'the child still receives the tap');
  });

  testWidgets('AnimatedCount counts to the new value',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(const AnimatedCount(value: 10)));
    await tester.pumpAndSettle();
    expect(find.text('10'), findsOneWidget);
    await tester.pumpWidget(_app(const AnimatedCount(value: 20)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('20'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('20'), findsOneWidget);
  });

  testWidgets('SkeletonList renders and disposes cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(
        _app(const SizedBox(height: 400, child: SkeletonList(count: 3))));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ShimmerBox), findsNWidgets(3));
    await tester.pumpWidget(_app(const SizedBox()));
  });
}
