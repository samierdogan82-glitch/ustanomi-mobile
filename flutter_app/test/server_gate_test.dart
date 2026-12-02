import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/app/server_gate.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/feed/feed_repository.dart';
import 'package:ustanomi_flutter/features/onboarding/onboarding.dart';

void main() {
  test('gate blocks only a release build without an API base', () {
    final ProviderContainer release = ProviderContainer(overrides: [
      isReleaseBuildProvider.overrideWithValue(true),
    ]);
    addTearDown(release.dispose);
    expect(release.read(apiClientProvider).isConfigured, isFalse,
        reason: 'tests run without USTANOMI_API_BASE');
    expect(release.read(serverGateBlocksProvider), isTrue);

    final ProviderContainer debug = ProviderContainer(overrides: [
      isReleaseBuildProvider.overrideWithValue(false),
    ]);
    addTearDown(debug.dispose);
    expect(debug.read(serverGateBlocksProvider), isFalse);
  });

  testWidgets('release build without server shows the stop page',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [isReleaseBuildProvider.overrideWithValue(true)],
      child: const UstanomiApp(),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text(ServerNotConfiguredPage.title), findsOneWidget);
    expect(find.text('@${demoFeed.first.handle}'), findsNothing,
        reason: 'no demo feed behind the gate');
  });

  testWidgets('debug build without server still runs the demo app',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        isReleaseBuildProvider.overrideWithValue(false),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        onboardingEnabledProvider.overrideWithValue(false),
      ],
      child: const UstanomiApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // restore splash
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text(ServerNotConfiguredPage.title), findsNothing);
    expect(find.text('@${demoFeed.first.handle}'), findsWidgets);
  });
}
