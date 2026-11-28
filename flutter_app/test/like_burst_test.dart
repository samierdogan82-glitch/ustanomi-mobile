import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/feed/like_burst.dart';

void main() {
  testWidgets('LikeBurst is invisible at rest and plays through',
      (WidgetTester tester) async {
    final AnimationController c = AnimationController(
        vsync: const TestVSync(), duration: const Duration(milliseconds: 900));
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: LikeBurst(animation: c)))));
    expect(find.byIcon(Icons.favorite), findsNothing);

    c.forward(from: 0);
    await tester.pump(); // first tick starts the clock
    await tester.pump(const Duration(milliseconds: 200));
    // Big heart + 8 particles while playing.
    expect(find.byIcon(Icons.favorite), findsNWidgets(LikeBurst.particles + 1));

    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.favorite), findsNothing);
  });

  testWidgets('PopOnChange pops only when the trigger changes',
      (WidgetTester tester) async {
    Widget app(Object trigger) => MaterialApp(
        home: PopOnChange(trigger: trigger, child: const Icon(Icons.star)));
    double scale() => tester
        .widget<ScaleTransition>(find.byType(ScaleTransition))
        .scale
        .value;

    await tester.pumpWidget(app(false));
    expect(scale(), 1, reason: 'no pop on first build');

    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(milliseconds: 16));
    expect(scale(), lessThan(1));
    await tester.pumpAndSettle();
    expect(scale(), 1);
  });
}
