import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/messages/notifications_screen.dart';
import 'package:ustanomi_flutter/features/requests/offers_screen.dart';

/// A fixed list, so a test can hand the screen exactly the rows it needs.
class _FixedNotifications implements NotificationsRepository {
  _FixedNotifications(this.items);
  final List<AppNotification> items;

  @override
  Future<({List<AppNotification> items, int unread})> list() async => (
        items: items,
        unread: items.where((AppNotification n) => !n.isRead).length,
      );

  @override
  Future<void> markRead(int id) async {}

  @override
  Future<void> markAllRead() async {}
}

AppNotification _n(String type, String link) => AppNotification(
      id: 9,
      type: type,
      title: 'Test bildirimi',
      body: '',
      deepLink: link,
      isRead: true,
      createdAt: DateTime.now(),
    );

/// Notifications at the start, the offers page and a probe route behind it.
GoRouter _router(List<String> visited) => GoRouter(
      initialLocation: '/notifications',
      routes: <RouteBase>[
        GoRoute(
            path: '/notifications',
            builder: (_, __) => const NotificationsScreen()),
        GoRoute(
          path: '/requests/:leadId/offers',
          builder: (BuildContext context, GoRouterState state) {
            visited.add(state.uri.path);
            return OffersScreen(
                leadId: int.parse(state.pathParameters['leadId']!));
          },
        ),
        GoRoute(
          path: '/jobs',
          builder: (BuildContext context, GoRouterState state) {
            visited.add(state.uri.path);
            return const Scaffold(body: Text('İşlerim sayfası'));
          },
        ),
      ],
    );

void main() {
  group('notificationRouteFor (mirrors includes/notifications.php)', () {
    test('accepts the marketplace routes', () {
      expect(
          notificationRouteFor('/requests/42/offers'), '/requests/42/offers');
      expect(notificationRouteFor('/requests/42/offer'), '/requests/42/offer');
      expect(notificationRouteFor('/jobs'), '/jobs');
      expect(notificationRouteFor('/profile'), '/profile');
      expect(notificationRouteFor('/messages/DM-4-9'), '/messages/DM-4-9');
    });
    test('ignores external, malformed and unknown links', () {
      expect(notificationRouteFor(''), isNull);
      expect(notificationRouteFor('https://evil.example/jobs'), isNull);
      expect(notificationRouteFor('//evil.example'), isNull);
      expect(notificationRouteFor('/jobs/../admin'), isNull);
      expect(notificationRouteFor('/admin/users'), isNull);
      expect(notificationRouteFor('/requests/42/offers/extra'), isNull);
    });
  });

  testWidgets('demo: tapping the new-offer notification opens the offers page',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final List<String> visited = <String>[];
    final GoRouter router = _router(visited);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationsRepositoryProvider
            .overrideWithValue(DemoNotificationsRepository()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Talebine yeni teklif geldi'));
    await tester.pumpAndSettle();

    expect(visited, <String>['/requests/1/offers']);
    expect(find.byType(OffersScreen), findsOneWidget);
    expect(find.text('Teklifler'), findsOneWidget);
  });

  testWidgets(
      'filter chips show one kind at a time; "Tümü" keeps unknown types',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final GoRouter router = _router(<String>[]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationsRepositoryProvider
            .overrideWithValue(DemoNotificationsRepository()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    // Demo inbox: one message, three offer/job rows.
    expect(find.text('Talebine yeni teklif geldi'), findsOneWidget);
    await tester.ensureVisible(find.text('Mesaj'));
    await tester.tap(find.text('Mesaj'));
    await tester.pumpAndSettle();
    expect(find.text('Talebine yeni teklif geldi'), findsNothing);
    await tester.ensureVisible(find.text('Sistem'));
    await tester.tap(find.text('Sistem'));
    await tester.pumpAndSettle();
    expect(find.text('Bu türde bildirim yok.'), findsOneWidget);
    await tester.ensureVisible(find.text('Teklif & iş'));
    await tester.tap(find.text('Teklif & iş'));
    await tester.pumpAndSettle();
    expect(find.text('Talebine yeni teklif geldi'), findsOneWidget);
    expect(NotificationFilter.all.matches('SOMETHING_NEW'), isTrue);
    expect(NotificationFilter.market.matches('SOMETHING_NEW'), isFalse);
  });

  testWidgets('accepted offer goes to jobs, an unknown link stays put',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final List<String> visited = <String>[];
    final GoRouter router = _router(visited);
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationsRepositoryProvider.overrideWithValue(_FixedNotifications(
          <AppNotification>[
            _n('SYSTEM', 'https://evil.example/jobs'),
            _n('OFFER_ACCEPTED', '/jobs'),
          ],
        )),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Test bildirimi').first);
    await tester.pumpAndSettle();
    expect(visited, isEmpty);
    expect(find.byType(NotificationsScreen), findsOneWidget);

    await tester.tap(find.text('Test bildirimi').last);
    await tester.pumpAndSettle();
    expect(visited, <String>['/jobs']);
    expect(find.text('İşlerim sayfası'), findsOneWidget);
  });
}
