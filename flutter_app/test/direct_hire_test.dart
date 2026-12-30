import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/messages/notifications_screen.dart';
import 'package:ustanomi_flutter/features/pro_onboarding/payout_profile.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/request_form_screen.dart';

import 'schedule_form_helper.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

/// Signed-in demo container (555 = verified pro, anything else = customer).
Future<ProviderContainer> _signedIn(String phone,
    {LeadsRepository? leads}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    if (leads != null) leadsRepositoryProvider.overrideWithValue(leads),
    payoutProfileRepositoryProvider.overrideWithValue(
        DemoPayoutProfileRepository(initial: kDemoReadyPayoutProfile)),
    socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _settle(WidgetTester tester, [int ms = 400]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

const LeadDraft _toDemoPro = LeadDraft(
  serviceTitle: 'Salon boyası',
  category: 'Boya & Badana',
  city: 'Ankara',
  details: 'Salon ve koridor, iki kat boya.',
  urgency: 'Esnek',
  targetProUserId: kDemoProUserId,
  targetProHandle: 'ayse.boya',
  sourceTalentPostId: 12,
);

void main() {
  group('Lead model', () {
    test('fromJson reads the direct-hire fields', () {
      final Lead l = Lead.fromJson(<String, Object?>{
        'leadId': 9,
        'serviceTitle': 'Salon boyası',
        'state': 'OPEN_FOR_OFFERS',
        'targetProUserId': '20',
        'targetProHandle': '@ayse.boya',
        'sourceTalentPostId': 12,
      });
      expect(l.isTargeted, isTrue);
      expect(l.isTargetedTo(20), isTrue);
      expect(l.isTargetedTo(21), isFalse);
      expect(l.targetProHandle, 'ayse.boya', reason: "'@' is stripped");
      expect(l.sourceTalentPostId, 12);
      expect(l.targetLabel, 'Doğrudan: @ayse.boya');
      expect(l.copyWith(state: 'CANCELLED').targetProUserId, 20);
    });

    test('untargeted lead has no target', () {
      final Lead l = Lead.fromJson(<String, Object?>{
        'leadId': 9,
        'serviceTitle': 'x',
        'targetProUserId': null,
        'targetProHandle': '',
      });
      expect(l.isTargeted, isFalse);
      expect(l.isTargetedTo(0), isFalse);
      expect(Lead.fromJson(<String, Object?>{'targetProUserId': 0}).isTargeted,
          isFalse);
    });

    test('LeadDraft sends the target only when there is one', () {
      final Map<String, Object?> j = _toDemoPro.toJson();
      expect(j['targetProUserId'], kDemoProUserId);
      expect(j['sourceTalentPostId'], 12);
      expect(j.containsKey('targetProHandle'), isFalse,
          reason: 'the server looks the handle up itself');
      const LeadDraft plain = LeadDraft(
          serviceTitle: 'Pano',
          category: 'Elektrik',
          city: 'İstanbul',
          details: 'Sigorta panosu yenileme.',
          urgency: 'Esnek');
      expect(plain.isTargeted, isFalse);
      expect(plain.toJson().containsKey('targetProUserId'), isFalse);
      expect(plain.toJson().containsKey('sourceTalentPostId'), isFalse);
    });
  });

  group('QuoteTarget', () {
    test('location carries the pro, post and prefill as query params', () {
      final Uri u = Uri.parse(const QuoteTarget(
        title: 'Boya & Badana – Ayşe Demir',
        category: 'Boya & Badana',
        city: 'Ankara',
        proUserId: 2,
        handle: '@ayse.boya',
        postId: 12,
      ).location);
      expect(u.path, '/requests/new');
      expect(u.queryParameters['proUserId'], '2');
      expect(u.queryParameters['postId'], '12');
      expect(u.queryParameters['handle'], 'ayse.boya');
      expect(u.queryParameters['category'], 'Boya & Badana');
      expect(u.queryParameters['city'], 'Ankara');
      expect(u.queryParameters['title'], 'Boya & Badana – Ayşe Demir');
    });

    test('without a pro the post and handle are dropped', () {
      final Uri u = Uri.parse(
          const QuoteTarget(title: 'Pano', handle: 'x', postId: 5).location);
      expect(u.queryParameters.keys, <String>['title']);
      expect(const QuoteTarget().location, '/requests/new');
    });
  });

  test('NEW_LEAD deep link is an allowed in-app route', () {
    expect(notificationRouteFor('/requests/42/offer'), '/requests/42/offer');
    expect(kNotificationRoutes, contains('/requests/*/offer'));
  });

  testWidgets('router: /requests/new query params prefill the form',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c = (await tester.runAsync(
        () => _signedIn('5321234567', leads: DemoLeadsRepository())))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) =>
            MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      ),
    ));
    await tester.pump();
    final GoRouter router = c.read(routerProvider);
    router.go(const QuoteTarget(
      title: 'Boya & Badana – Ayşe Demir',
      category: 'Boya & Badana',
      city: 'Ankara',
      proUserId: 2,
      handle: 'ayse.boya',
      postId: 12,
    ).location);
    await _settle(tester);

    expect(router.state.uri.path, '/requests/new');
    expect(router.state.uri.queryParameters['proUserId'], '2');
    expect(find.byKey(const Key('direct-privacy-notice')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Bu talep @ayse\.boya hesabına gidecek')),
      findsOneWidget,
    );
    expect(find.byType(FilterChip), findsNothing,
        reason: '043 initial viewport hides open category chips');

    await tester.tap(find.byKey(const Key('direct-service-row')));
    await _settle(tester);
    expect(
        tester
            .widget<FilterChip>(
                find.widgetWithText(FilterChip, 'Boya & Badana'))
            .selected,
        isTrue);
    expect(find.text('Boya & Badana – Ayşe Demir'), findsWidgets);
    await tester.tap(find.byKey(const Key('sheet-service-save')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('direct-area-row')));
    await _settle(tester);
    expect(find.text('Ankara'), findsWidgets, reason: 'city prefilled');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await _settle(tester);

    expect(find.text('Talebi gönder'), findsOneWidget);
    expect(find.text('Talebi yayınla'), findsNothing);
    expect(find.text('Talebi incele'), findsNothing);
  });

  testWidgets('router: plain /requests/new has no target chip',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) =>
            MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      ),
    ));
    await tester.pump();
    c.read(routerProvider).go('/requests/new?postId=12&handle=ayse.boya');
    await _settle(tester);
    expect(find.textContaining('hesabına gidecek'), findsNothing,
        reason: 'post/handle without proUserId is not a direct hire');
    expect(find.byKey(const Key('direct-privacy-notice')), findsNothing);
    expect(find.text('Hizmet talebi oluştur'), findsOneWidget);
    expect(find.text('Talebi incele'), findsOneWidget);
    expect(find.text('Talebi gönder'), findsNothing);
  });

  testWidgets('pro profile "Teklif al" opens a direct-hire form for that pro',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    final List<Uri> visited = <Uri>[];
    final GoRouter router = GoRouter(
      initialLocation: '/pro/ayse.boya',
      routes: <RouteBase>[
        GoRoute(
          path: '/pro/:handle',
          builder: (_, GoRouterState s) =>
              ProProfileScreen(handle: s.pathParameters['handle']!),
        ),
        GoRoute(
          path: '/requests/new',
          builder: (_, GoRouterState s) {
            visited.add(s.uri);
            return const Scaffold(body: Text('form'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Teklif al'));
    await tester.pumpAndSettle();

    expect(visited, hasLength(1));
    // Demo profile ids follow the feed order: ayse.boya is the second pro.
    expect(visited.single.queryParameters['proUserId'], '$kDemoProUserId');
    expect(visited.single.queryParameters['handle'], 'ayse.boya');
    expect(visited.single.queryParameters['city'], 'Konya');
    expect(visited.single.queryParameters.containsKey('postId'), isFalse);
  });

  testWidgets('form sends the target and the customer list shows the chip',
      (WidgetTester tester) async {
    _phone(tester);
    final DemoLeadsRepository repo = DemoLeadsRepository();
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567', leads: repo)))!;
    addTearDown(c.dispose);
    Lead? created;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: RequestFormScreen(
          initialTitle: 'Salon boyası',
          initialCategory: 'Boya & Badana',
          initialCity: 'Ankara',
          targetProUserId: kDemoProUserId,
          targetProHandle: 'ayse.boya',
          sourceTalentPostId: 12,
          onCreated: (Lead l) => created = l,
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('direct-privacy-notice')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Bu talep @ayse\.boya hesabına gidecek')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('direct-service-row')));
    await _settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Ayrıntılar'), 'Salon ve koridor.');
    await tester.tap(find.byKey(const Key('sheet-service-save')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('direct-area-row')));
    await _settle(tester);
    await fillSchedule(tester, 'Çankaya');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('direct-submit-cta')));
    await _settle(tester, 500);

    expect(created, isNotNull);
    expect(created!.isTargetedTo(kDemoProUserId), isTrue);
    expect(created!.targetProHandle, 'ayse.boya');
    expect(created!.sourceTalentPostId, 12);

    // The customer's list marks it as a direct request.
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await _settle(tester);
    expect(find.text('Salon boyası'), findsOneWidget);
    expect(find.text('Doğrudan: @ayse.boya'), findsOneWidget);
    expect(find.text('Sana özel'), findsNothing,
        reason: 'the pro badge belongs to the usta panel');
  });

  testWidgets(
      'demo flow: the targeted lead reaches the 555 pro with "Sana özel"',
      (WidgetTester tester) async {
    _phone(tester);
    final DemoLeadsRepository repo = DemoLeadsRepository();
    // The customer created two direct requests; only one is for pro #2.
    // Demo repositories use real delays, so this runs outside FakeAsync.
    final ProviderContainer c = (await tester.runAsync(() async {
      await repo.create(_toDemoPro);
      await repo.create(const LeadDraft(
        serviceTitle: 'Başkasına özel iş',
        category: 'Tesisat',
        city: 'İzmir',
        details: 'Bu talep üçüncü ustaya gitti.',
        urgency: 'Esnek',
        targetProUserId: 3,
        targetProHandle: 'ali.tesisat',
      ));
      return _signedIn('5551234567', leads: repo);
    }))!;
    addTearDown(c.dispose);
    expect(c.read(authControllerProvider).user?.id, kDemoProUserId);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await _settle(tester);
    expect(find.text('Usta paneli'), findsOneWidget);
    expect(find.text('Salon boyası'), findsOneWidget);
    expect(find.text('Sana özel'), findsOneWidget);
    expect(find.text('Başkasına özel iş'), findsNothing,
        reason: 'a lead addressed to another pro stays hidden');
    expect(find.text('Banyo bataryası değişimi'), findsOneWidget,
        reason: 'untargeted open leads are still listed');
    expect(find.text('Doğrudan: @ayse.boya'), findsNothing,
        reason: 'the customer chip is not shown to the pro');
  });

  testWidgets('guest "Teklif al" keeps direct-hire target through OTP login',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(c.dispose);
    final List<Uri> visited = <Uri>[];
    final GoRouter router = GoRouter(
      initialLocation: '/pro/ayse.boya',
      routes: <RouteBase>[
        GoRoute(
          path: '/pro/:handle',
          builder: (_, GoRouterState s) =>
              ProProfileScreen(handle: s.pathParameters['handle']!),
        ),
        GoRoute(
          path: '/login',
          builder: (BuildContext context, GoRouterState s) {
            final String? from = s.uri.queryParameters['from'];
            visited.add(s.uri);
            return Scaffold(
              body: ElevatedButton(
                onPressed: () => context.go(from!),
                child: const Text('OTP Tamamlandı'),
              ),
            );
          },
        ),
        GoRoute(
          path: '/requests/new',
          builder: (_, GoRouterState s) {
            visited.add(s.uri);
            return const Scaffold(body: Text('Hedef form açıldı'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Teklif al'));
    await tester.pumpAndSettle();
    final Uri loginUri = visited.first;
    expect(loginUri.path, '/login');
    final String? from = loginUri.queryParameters['from'];
    expect(from, isNotNull);
    final Uri target = Uri.parse(from!);
    expect(target.path, '/requests/new');
    expect(target.queryParameters['proUserId'], '$kDemoProUserId');
    expect(target.queryParameters['handle'], 'ayse.boya');
    expect(target.queryParameters['city'], 'Konya');

    await tester.tap(find.text('OTP Tamamlandı'));
    await tester.pumpAndSettle();
    expect(find.text('Hedef form açıldı'), findsOneWidget);
    expect(visited.last.queryParameters['proUserId'], '$kDemoProUserId');
  });
}
