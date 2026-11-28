import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/inbox_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/messages/notifications_screen.dart';

void main() {
  group('maskContactInfo (mirrors includes/messaging.php)', () {
    for (final String s in <String>[
      'Beni ara 05321234567',
      '+90 532 123 45 67',
      '0532-123.45.67',
      '0 5 3 2 1 2 3 4 5 6 7',
      'TR33 0006 1005 1978 6457 8413 26',
      'ali.usta@gmail.com',
    ]) {
      test('hides "$s"', () {
        final String out = maskContactInfo(s);
        expect(out, contains(kContactHidden));
        expect(RegExp(r'\d{4}').hasMatch(out.replaceAll(kContactHidden, '')),
            isFalse);
      });
    }
    test('leaves normal talk alone', () {
      const String s = 'Yarın 14:30 gelirim, işçilik 1.500 TL, 3 oda 120 m2.';
      expect(maskContactInfo(s), s);
      expect(containsContactInfo(s), isFalse);
    });
  });

  test('chatTimeLabel', () {
    final DateTime now = DateTime(2026, 3, 10, 15);
    expect(chatTimeLabel(DateTime(2026, 3, 10, 9, 5), now: now), '09:05');
    expect(chatTimeLabel(DateTime(2026, 3, 9, 22), now: now), 'Dün');
    expect(chatTimeLabel(DateTime(2026, 2, 1), now: now), '01.02');
  });

  testWidgets('chat: warns about contact info, sends it masked',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final DemoMessagesRepository repo = DemoMessagesRepository();

    await tester.pumpWidget(ProviderScope(
      overrides: [messagesRepositoryProvider.overrideWithValue(repo)],
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-2', pollInterval: null)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Usta Mehmet'), findsOneWidget);
    expect(find.text('Malzeme dahil mi?'), findsOneWidget);
    expect(find.textContaining('ödeme havuza alınana kadar'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Numaram 0532 123 45 67');
    await tester.pump();
    expect(find.textContaining('gönderilince gizlenecek'), findsOneWidget);

    await tester.tap(find.byTooltip('Gönder'));
    await tester.pumpAndSettle();
    expect(find.text('Numaram $kContactHidden'), findsOneWidget);
    expect(find.textContaining('0532'), findsNothing);
    expect(find.textContaining('İletişim bilgileri'), findsOneWidget);
  });

  testWidgets('inbox shows unread, opening the chat clears it',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final DemoMessagesRepository repo = DemoMessagesRepository();
    final ProviderContainer c = ProviderContainer(overrides: [
      messagesRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: InboxScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Usta Mehmet'), findsOneWidget);
    expect(c.read(inboxProvider).value!.totalUnread, 1);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-2', pollInterval: null)),
    ));
    await tester.pumpAndSettle();
    c.invalidate(inboxProvider);
    expect((await c.read(inboxProvider.future)).totalUnread, 0);
  });

  testWidgets('notifications: mark all read', (WidgetTester tester) async {
    final ProviderContainer c = ProviderContainer(overrides: [
      notificationsRepositoryProvider
          .overrideWithValue(DemoNotificationsRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: NotificationsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Usta Mehmet sana mesaj gönderdi'), findsOneWidget);
    expect(c.read(notificationsProvider).value!.unread, 2);

    await tester.tap(find.text('Tümünü okundu say'));
    await tester.pumpAndSettle();
    expect(c.read(notificationsProvider).value!.unread, 0);
    expect(find.text('Tümünü okundu say'), findsNothing);
  });
}
