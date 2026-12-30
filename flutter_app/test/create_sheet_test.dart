import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/create_sheet.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;

/// A tiny router whose screens just name their path.
GoRouter _router() => GoRouter(routes: <RouteBase>[
      GoRoute(
          path: '/',
          builder: (BuildContext context, _) => Scaffold(
              body: Center(
                  child: TextButton(
                      onPressed: () => showCreateSheet(context),
                      child: const Text('+'))))),
      for (final String p in <String>[
        '/upload',
        '/stories/new',
        '/requests/new',
        '/login'
      ])
        GoRoute(path: p, builder: (_, __) => Scaffold(body: Text('route:$p'))),
    ]);

Future<ProviderContainer> _app(WidgetTester tester, String? phone) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
  ]);
  addTearDown(c.dispose);
  if (phone != null) {
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: phone);
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
  }
  await tester.pumpWidget(UncontrolledProviderScope(
      container: c, child: MaterialApp.router(routerConfig: _router())));
  await tester.tap(find.text('+'));
  await tester.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('customer: video and request, no story', (WidgetTester t) async {
    await _app(t, '5321234567');
    expect(find.text(kCreateVideo), findsOneWidget);
    expect(find.text(kCreateRequest), findsOneWidget);
    expect(find.text(kCreateStory), findsNothing);

    await t.tap(find.text(kCreateRequest));
    await t.pumpAndSettle();
    expect(find.text('route:/requests/new'), findsOneWidget);
  });

  testWidgets('pro: story is offered and opens the story uploader',
      (WidgetTester t) async {
    await _app(t, '5550000000'); // demo: 555 = verified pro
    expect(find.text(kCreateStory), findsOneWidget);
    await t.tap(find.text(kCreateStory));
    await t.pumpAndSettle();
    expect(find.text('route:/stories/new'), findsOneWidget);
  });

  testWidgets('video opens the uploader', (WidgetTester t) async {
    await _app(t, '5321234567');
    await t.tap(find.text(kCreateVideo));
    await t.pumpAndSettle();
    expect(find.text('route:/upload'), findsOneWidget);
  });

  testWidgets('UST-150 008 synthetic pro state shows Hikâye paylaş',
      (WidgetTester t) async {
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      localSampleMediaProvider.overrideWithValue(true),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: _router())));
    await t.tap(find.text('+'));
    await t.pumpAndSettle();
    expect(find.text(kCreateStory), findsOneWidget);
    expect(find.text('Usta hesabınla paylaş'), findsOneWidget);
    expect(find.text('2 kayıt'), findsOneWidget);
  });
}
