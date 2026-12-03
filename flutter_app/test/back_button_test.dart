import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/nav.dart';

/// The six screens with a custom arrow used `onPressed: () => backOrHome(..)`,
/// which built a widget and never navigated. They now share [goBackOrHome].
void main() {
  testWidgets('goBackOrHome pops when there is history',
      (WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(leading: backOrHome(c)),
              body: Builder(
                builder: (BuildContext inner) => TextButton(
                  onPressed: () => goBackOrHome(inner),
                  child: const Text('geri'),
                ),
              ),
            ),
          )),
          child: const Text('aç'),
        ),
      ),
    ));
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    expect(find.text('geri'), findsOneWidget);
    await t.tap(find.text('geri'));
    await t.pumpAndSettle();
    expect(find.text('geri'), findsNothing);
    expect(find.text('aç'), findsOneWidget);
  });

  testWidgets('goBackOrHome goes to /feed when opened cold',
      (WidgetTester t) async {
    final GoRouter router = GoRouter(
      initialLocation: '/deep',
      routes: <RouteBase>[
        GoRoute(path: '/feed', builder: (_, __) => const Text('akış')),
        GoRoute(
          path: '/deep',
          builder: (_, __) => Builder(
            builder: (BuildContext c) => Column(children: <Widget>[
              backOrHome(c) ?? const SizedBox(),
              TextButton(
                  onPressed: () => goBackOrHome(c), child: const Text('geri')),
            ]),
          ),
        ),
      ],
    );
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await t.pumpAndSettle();
    expect(find.byTooltip('Ana sayfa'), findsOneWidget,
        reason: 'no history → home button instead of an arrow');
    await t.tap(find.text('geri'));
    await t.pumpAndSettle();
    expect(find.text('akış'), findsOneWidget);
  });
}
