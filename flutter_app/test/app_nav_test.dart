import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/home/post_card.dart';
import 'package:ustanomi_flutter/features/onboarding/onboarding.dart';
import 'package:ustanomi_flutter/features/profile/account_repository.dart';
import 'package:ustanomi_flutter/features/settings/settings_screen.dart';

void main() {
  testWidgets('real app: deleting the account lands on the home feed',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        onboardingEnabledProvider.overrideWithValue(false),
        accountRepositoryProvider.overrideWithValue(DemoAccountRepository()),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // restore splash
    await tester.pump(const Duration(milliseconds: 500));

    final ProviderContainer c =
        ProviderScope.containerOf(tester.element(find.byType(UstanomiApp)));
    final AuthController auth = c.read(authControllerProvider.notifier);
    await tester.runAsync(() async {
      await auth.requestCode(rawPhone: '5321234567');
      await auth.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pump();
    expect(c.read(authControllerProvider).isLoggedIn, isTrue);

    final GoRouter router = c.read(routerProvider);
    router.push(kSettingsPath);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.scrollUntilVisible(find.text('Hesabımı sil'), 300);
    await tester.tap(find.text('Hesabımı sil'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Kalıcı olarak sil'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    // The app has no '/' route: the home tab is '/feed'.
    expect(router.routerDelegate.currentConfiguration.uri.path, '/feed');
    expect(find.byType(FeedPager), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('real app: home opens on the full-screen video feed',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        onboardingEnabledProvider.overrideWithValue(false),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // restore splash
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(FeedPager), findsOneWidget);
    expect(find.byType(PostCard), findsNothing, reason: 'no card list');
    // Two views only: the pros you follow and the feed picked for you.
    expect(find.text('Takip'), findsOneWidget);
    expect(find.text('Senin için'), findsOneWidget);
    expect(find.text('Akış'), findsNothing);
    expect(find.text('Videolar'), findsNothing);
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);
    expect(find.text('Teklif al'), findsWidgets);
  });

  testWidgets('real app: tapping the handle in the feed opens the profile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        onboardingEnabledProvider.overrideWithValue(false),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // restore splash
    await tester.pump(const Duration(milliseconds: 500));

    final Finder handle = find.text('@${demoFeed.first.handle}');
    expect(handle, findsWidgets);
    await tester.tap(handle.first, warnIfMissed: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Mehmet Kaya'), findsWidgets);
    expect(find.text('Takip et'), findsOneWidget);
  });
}
