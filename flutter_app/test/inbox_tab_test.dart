import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/messages/inbox_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  testWidgets('bottom bar: "Gelen kutusu" tab with notifications and requests',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
      inboxProvider.overrideWithValue(
          const AsyncValue<({List<ChatThread> threads, int totalUnread})>.data(
              (threads: <ChatThread>[], totalUnread: 0))),
      notificationsProvider.overrideWithValue(
          const AsyncValue<({List<AppNotification> items, int unread})>.data(
              (items: <AppNotification>[], unread: 3))),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) =>
            MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      ),
    ));
    c.read(routerProvider).go('/profile');
    await _settle(tester);

    expect(find.byTooltip(kInboxTabLabel), findsOneWidget);
    await tester.tap(find.byTooltip(kInboxTabLabel));
    await _settle(tester);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(find.text(kInboxNotificationsRow), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // unread notifications badge

    await tester.tap(find.text(kInboxRequestsRow));
    await _settle(tester);
    expect(find.byType(RequestsScreen), findsOneWidget);
    // Still inside the shell: the bottom bar stays.
    expect(find.byTooltip(kInboxTabLabel), findsOneWidget);
  });
}
