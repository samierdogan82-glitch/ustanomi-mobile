import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/lead_photo_strip.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/request_form_screen.dart';

import 'schedule_form_helper.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

/// Signed-in demo container; [picked] fakes the gallery.
Future<ProviderContainer> _signedIn(String phone,
    {LeadsRepository? repo, List<String> picked = const <String>[]}) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    if (repo != null) leadsRepositoryProvider.overrideWithValue(repo),
    leadPhotoPickerProvider.overrideWithValue(
        (int remaining) async => picked.take(remaining).toList()),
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

const LeadDraft _draft = LeadDraft(
  serviceTitle: 'Kombi bakımı',
  category: 'Klima & Kombi',
  city: 'Ankara',
  details: 'Yıllık bakım ve petek temizliği.',
  urgency: 'Esnek',
);

void main() {
  group('Lead model', () {
    test('fromJson reads photos, expiresAt and cancelledAt', () {
      final Lead l = Lead.fromJson(<String, Object?>{
        'leadId': 12,
        'serviceTitle': 'Kombi bakımı',
        'state': 'OPEN_FOR_OFFERS',
        'photos': <Object?>[
          'https://cdn.example.com/uploads/documents/a.jpg',
          '',
          'https://cdn.example.com/uploads/documents/b.webp',
        ],
        'createdAt': '2020-11-30 12:00:00',
        'expiresAt': '2020-12-14 12:00:00',
        'cancelledAt': null,
      });
      expect(l.photos, hasLength(2));
      expect(l.photos.first, endsWith('a.jpg'));
      expect(l.expiresAt, DateTime.utc(2020, 12, 14, 12).toLocal());
      expect(l.createdAt, isNotNull);
      expect(l.cancelledAt, isNull);
      expect(l.isOpen, isFalse, reason: 'deadline is in the past');
      expect(l.effectiveState(DateTime.utc(2020, 12, 1)), 'OPEN_FOR_OFFERS');
      expect(l.effectiveState(DateTime.utc(2020, 12, 14, 12)), 'EXPIRED');
      expect(l.stateLabel, 'Süresi doldu');
    });

    test('missing photos and times are tolerated', () {
      final Lead l = Lead.fromJson(<String, Object?>{'leadId': 1});
      expect(l.photos, isEmpty);
      expect(l.expiresAt, isNull);
      expect(l.isOpen, isTrue);
      expect(l.canAddPhotos, isTrue);
    });

    test('state labels for cancelled and expired', () {
      const Lead base = Lead(
          leadId: 1,
          serviceTitle: 't',
          category: 'c',
          city: 'İstanbul',
          details: '',
          urgency: 'Esnek',
          state: 'CANCELLED');
      expect(base.stateLabel, 'İptal edildi');
      expect(base.isCancelled, isTrue);
      expect(base.canCancel, isFalse);
      expect(base.copyWith(state: 'EXPIRED').stateLabel, 'Süresi doldu');
      expect(base.copyWith(state: 'EXPIRED').isExpired, isTrue);
      expect(base.copyWith(state: 'OPEN_FOR_OFFERS').canCancel, isTrue);
    });

    test('canAddPhotos stops at five', () {
      final Lead l = Lead.fromJson(<String, Object?>{
        'leadId': 1,
        'state': 'OPEN_FOR_OFFERS',
        'photos': List<String>.filled(5, 'https://x/a.jpg'),
      });
      expect(Lead.maxPhotos, 5);
      expect(l.canAddPhotos, isFalse);
    });
  });

  group('demo cancel flow', () {
    test('controller cancels an open lead once', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
      ]);
      addTearDown(c.dispose);
      final List<Lead> before = await c.read(leadsProvider.future);
      final Lead open = before.first;
      expect(open.canCancel, isTrue);

      final Lead cancelled =
          await c.read(leadsProvider.notifier).cancel(open.leadId);
      expect(cancelled.state, 'CANCELLED');
      expect(cancelled.cancelledAt, isNotNull);
      expect(c.read(leadsProvider).value!.first.stateLabel, 'İptal edildi');

      await expectLater(
        c.read(leadsProvider.notifier).cancel(open.leadId),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.statusCode, 'status', 409)),
      );
    });

    test('photos upload one by one and stop at five', () async {
      final ProviderContainer c = ProviderContainer(overrides: [
        leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
      ]);
      addTearDown(c.dispose);
      await c.read(leadsProvider.future);
      final Lead lead = await c.read(leadsProvider.notifier).create(_draft);
      final int n = await c.read(leadsProvider.notifier).addPhotos(
          lead.leadId, <String>['/no/a.jpg', '/no/b.jpg', '/no/c.jpg']);
      expect(n, 3);
      expect(c.read(leadsProvider).value!.first.photos, hasLength(3));

      await expectLater(
        c.read(leadsProvider.notifier).addPhotos(
            lead.leadId, <String>['/no/d.jpg', '/no/e.jpg', '/no/f.jpg']),
        throwsA(isA<ApiException>().having(
            (ApiException e) => e.errorCode, 'code', 'LEAD_PHOTO_LIMIT')),
      );
      expect(c.read(leadsProvider).value!.first.photos, hasLength(5));
    });
  });

  testWidgets('customer cancels an open lead from the list after confirming',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c = (await tester
        .runAsync(() => _signedIn('5321234567', repo: DemoLeadsRepository())))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await _settle(tester);
    expect(find.text('Sigorta panosu yenileme'), findsOneWidget);
    expect(find.text('Aktif talebi iptal et'), findsOneWidget);

    // Dismissing keeps the lead open.
    await tester.tap(find.text('Aktif talebi iptal et'));
    await _settle(tester);
    expect(find.text('Vazgeç'), findsOneWidget);
    await tester.tap(find.text('Vazgeç'));
    await _settle(tester);
    expect(find.textContaining('yeni teklif'), findsOneWidget);

    await tester.tap(find.text('Aktif talebi iptal et'));
    await _settle(tester);
    expect(find.text('Talep iptal edilsin mi?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-cancel-lead-cta')));
    await _settle(tester);
    await _settle(tester);

    expect(find.text('Talep kapandı'), findsOneWidget);
    expect(find.text('Talep iptal edildi.'), findsOneWidget);
    await tester.tap(find.byTooltip('Back').evaluate().isNotEmpty
        ? find.byTooltip('Back')
        : find.byIcon(Icons.arrow_back));
    await _settle(tester);

    expect(find.text('İptal edildi'), findsOneWidget);
    expect(find.text('Aktif talebi iptal et'), findsNothing);
  });

  testWidgets('form uploads the picked photos after creating the lead',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final DemoLeadsRepository repo = DemoLeadsRepository();
    final ProviderContainer c = (await tester.runAsync(() => _signedIn(
        '5321234567',
        repo: repo,
        picked: <String>['/no/such/a.jpg', '/no/such/b.jpg'])))!;
    addTearDown(c.dispose);

    Lead? created;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: RequestFormScreen(
            initialTitle: 'Banyo',
            initialCategory: 'Tesisat',
            onCreated: (Lead l) => created = l),
      ),
    ));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('general-photos-tile')));
    await _settle(tester);
    expect(find.text('İşin fotoğrafları'), findsWidgets);
    expect(find.text('Galeriden ekle'), findsOneWidget);
    await tester.tap(find.text('Galeriden ekle'));
    await _settle(tester);
    expect(find.textContaining('2 fotoğraf'), findsWidgets);

    // Removing one leaves one.
    await tester.tap(find.byIcon(Icons.close).first);
    await _settle(tester);
    expect(find.textContaining('1 fotoğraf'), findsWidgets);
    await tester.tap(find.byKey(const Key('photos-done')));
    await _settle(tester);
    expect(find.text('1 fotoğraf eklendi'), findsOneWidget);

    await tester.tap(find.byKey(const Key('general-details-tile')));
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Ayrıntılar'),
        'Batarya değişimi, 2 adet, hafta sonu uygun.');
    await tester.tap(find.byKey(const Key('sheet-details-save')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('general-area-tile')));
    await _settle(tester);
    await fillSchedule(tester, 'Karatay');
    await tester.tap(find.byKey(const Key('sheet-area-save')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('request-review-cta')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('request-review-submit')));
    await _settle(tester, 600);
    await _settle(tester, 600);

    expect(created, isNotNull);
    expect(created!.photos, <String>['/no/such/b.jpg']);
    final List<Lead> mine = await repo.myLeads();
    expect(mine.first.photos, hasLength(1));
  });

  testWidgets('pro list hides cancelled and expired leads and shows photos',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c = (await tester
        .runAsync(() => _signedIn('5551234567', repo: _FakeProLeads())))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await _settle(tester);
    expect(find.text('Usta paneli'), findsOneWidget);
    expect(find.text('Açık ve fotoğraflı'), findsOneWidget);
    expect(find.text('İptal edilmiş'), findsNothing);
    expect(find.text('Süresi dolmuş'), findsNothing);
    expect(find.byType(LeadPhotoStrip), findsOneWidget);
    expect(find.bySemanticsLabel('Talep fotoğrafı 1'), findsOneWidget);
  });
}

/// Pro leads in every lifecycle state; photos point at a missing local file so
/// the strip renders its placeholder without touching the network.
class _FakeProLeads implements LeadsRepository {
  @override
  Future<List<Lead>> proLeads() async => <Lead>[
        const Lead(
            leadId: 1,
            serviceTitle: 'Açık ve fotoğraflı',
            category: 'Elektrik',
            city: 'İstanbul',
            details: 'd',
            urgency: 'Esnek',
            state: 'OPEN_FOR_OFFERS',
            photos: <String>['/no/such/photo.jpg']),
        const Lead(
            leadId: 2,
            serviceTitle: 'İptal edilmiş',
            category: 'Elektrik',
            city: 'İstanbul',
            details: 'd',
            urgency: 'Esnek',
            state: 'CANCELLED'),
        Lead(
            leadId: 3,
            serviceTitle: 'Süresi dolmuş',
            category: 'Elektrik',
            city: 'İstanbul',
            details: 'd',
            urgency: 'Esnek',
            state: 'OPEN_FOR_OFFERS',
            expiresAt: DateTime.now().subtract(const Duration(hours: 1))),
      ];

  @override
  Future<List<Lead>> myLeads() => proLeads();
  @override
  Future<Lead> create(LeadDraft draft) => throw UnimplementedError();
  @override
  Future<Lead> cancel(int leadId) => throw UnimplementedError();
  @override
  Future<String> uploadPhoto(int leadId, String filePath) =>
      throw UnimplementedError();
}
