import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/main_menu_screen.dart';
import 'package:ustanomi_flutter/app/theme.dart';

void main() {
  testWidgets(
      'UST-150 007 Ana menü renders all five items and navigates to feed',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final GoRouter router = GoRouter(
      initialLocation: '/menu',
      routes: <RouteBase>[
        GoRoute(path: '/menu', builder: (_, __) => const MainMenuScreen()),
        GoRoute(
            path: '/feed',
            builder: (_, __) => const Scaffold(body: Text('FEED_TARGET'))),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(
      theme: buildUstanomiTheme(brightness: Brightness.light),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ana menü'), findsOneWidget);
    expect(find.text('USTANOMI'), findsOneWidget);
    expect(find.text('Bugün hangi işi halletmek istersin?'), findsOneWidget);
    expect(find.text('Ana Sayfa'), findsWidgets);
    expect(find.text('Keşfet'), findsWidgets);
    expect(find.text('Oluştur'), findsOneWidget);
    expect(find.text('Gelen kutusu'), findsWidgets);
    expect(find.text('Profil'), findsWidgets);

    await tester.tap(find.byKey(const Key('main-menu-feed-cta')));
    await tester.pumpAndSettle();
    expect(find.text('FEED_TARGET'), findsOneWidget);
  });
}
