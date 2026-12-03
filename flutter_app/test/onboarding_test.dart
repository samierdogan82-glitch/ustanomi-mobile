import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/onboarding/onboarding.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

Future<void> _pumpApp(WidgetTester tester, SessionStore store) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [sessionStoreProvider.overrideWithValue(store)],
    child: const UstanomiApp(),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  test('redirect rule', () {
    expect(onboardingRedirect(true, '/feed'), kOnboardingPath);
    expect(onboardingRedirect(true, '/login'), kOnboardingPath);
    expect(onboardingRedirect(true, kOnboardingPath), isNull);
    expect(onboardingRedirect(false, '/feed'), isNull);
    expect(onboardingRedirect(false, kOnboardingPath), '/feed');
  });

  test('controller: pending on a fresh install, never again after complete',
      () async {
    final MemorySessionStore store = MemorySessionStore();
    ProviderContainer c = ProviderContainer(
        overrides: [sessionStoreProvider.overrideWithValue(store)]);
    expect(c.read(onboardingProvider), isFalse); // before the store is read
    await c.read(onboardingProvider.notifier).load();
    expect(c.read(onboardingProvider), isTrue);
    await c.read(onboardingProvider.notifier).complete();
    expect(c.read(onboardingProvider), isFalse);
    expect(await store.read(kOnboardingSeenKey), '1');
    c.dispose();

    c = ProviderContainer(
        overrides: [sessionStoreProvider.overrideWithValue(store)]);
    await c.read(onboardingProvider.notifier).load();
    expect(c.read(onboardingProvider), isFalse);
    c.dispose();
  });

  test('controller: someone with a saved account is not shown the intro',
      () async {
    final MemorySessionStore store = MemorySessionStore();
    await store.write(kSavedAccountKey, jsonEncode(<String, Object?>{}));
    final ProviderContainer c = ProviderContainer(
        overrides: [sessionStoreProvider.overrideWithValue(store)]);
    addTearDown(c.dispose);
    await c.read(onboardingProvider.notifier).load();
    expect(c.read(onboardingProvider), isFalse);
  });

  test('controller: switched off, the store is not consulted', () async {
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      onboardingEnabledProvider.overrideWithValue(false),
    ]);
    addTearDown(c.dispose);
    await c.read(onboardingProvider.notifier).load();
    expect(c.read(onboardingProvider), isFalse);
  });

  testWidgets('real app, fresh install: three pages, then the feed',
      (WidgetTester tester) async {
    _phone(tester);
    final MemorySessionStore store = MemorySessionStore();
    await _pumpApp(tester, store);

    expect(find.text('Uzmanın işini önce izle'), findsOneWidget);
    expect(find.text('@${demoFeed.first.handle}'), findsNothing);
    expect(find.text('Devam'), findsOneWidget);

    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();
    expect(find.text('Talebini yaz, teklif al'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();
    expect(find.text('Ödemen güvende'), findsOneWidget);
    expect(find.text('Başla'), findsOneWidget);

    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('onboarding-next')), findsNothing);
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);
    expect(await store.read(kOnboardingSeenKey), '1');
  });

  testWidgets('real app: "Atla" goes straight to the feed and is remembered',
      (WidgetTester tester) async {
    _phone(tester);
    final MemorySessionStore store = MemorySessionStore();
    await _pumpApp(tester, store);
    await tester.tap(find.byKey(const Key('onboarding-skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);

    // Next launch: no intro.
    await tester.pumpWidget(const SizedBox());
    await _pumpApp(tester, store);
    expect(find.byKey(const Key('onboarding-skip')), findsNothing);
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);
  });

  testWidgets('swiping moves between pages', (WidgetTester tester) async {
    _phone(tester);
    await _pumpApp(tester, MemorySessionStore());
    await tester.fling(
        find.byKey(const Key('onboarding-pages')), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Talebini yaz, teklif al'), findsOneWidget);
    expect(find.bySemanticsLabel('Sayfa 2 / 3'), findsOneWidget);
  });

  testWidgets('while pending, other routes lead to the intro; later it is gone',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(onboardingProvider.notifier).load());
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (_, WidgetRef ref, __) =>
            MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      ),
    ));
    await tester.pump();
    final GoRouter router = c.read(routerProvider);
    router.go('/login');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('onboarding-skip')), findsOneWidget);

    await tester.runAsync(() => c.read(onboardingProvider.notifier).complete());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('onboarding-skip')), findsNothing);
    router.go(kOnboardingPath);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('onboarding-skip')), findsNothing);
  });
}
