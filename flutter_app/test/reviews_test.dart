import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_screen.dart';
import 'package:ustanomi_flutter/features/reviews/review_models.dart';
import 'package:ustanomi_flutter/features/reviews/review_sheet.dart';
import 'package:ustanomi_flutter/features/reviews/reviews_repository.dart';
import 'package:ustanomi_flutter/features/reviews/reviews_section.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

/// Answers every request with [body] and records the last request.
class _CannedAdapter implements HttpClientAdapter {
  _CannedAdapter(this.body);
  final Object body;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
      RequestOptions options, Stream<Uint8List>? _, Future<void>? __) async {
    last = options;
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

Future<ProviderContainer> _signedIn(String phone) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: phone, serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

const Map<String, Object?> _reviewJson = <String, Object?>{
  'id': 3,
  'jobId': 9,
  'reviewerUserId': 7,
  'proUserId': 12,
  'reviewerName': 'Ahmet Y.',
  'stars': '5',
  'comment': 'Harika',
  'reply': null,
  'repliedAt': null,
  'createdAt': '2026-11-30 10:00:00',
  'mine': false,
};

void main() {
  test('JobReview.fromJson reads reviews.php rows', () {
    final JobReview r = JobReview.fromJson(_reviewJson);
    expect(r.id, 3);
    expect(r.jobId, 9);
    expect(r.stars, 5);
    expect(r.comment, 'Harika');
    expect(r.reply, isNull);
    expect(r.hasReply, isFalse);
    expect(r.createdAt.isUtc, isFalse, reason: 'server UTC -> local');
    final JobReview answered = r.withReply('Teşekkürler');
    expect(answered.hasReply, isTrue);
    expect(answered.repliedAt, isNotNull);
  });

  test('draft validation mirrors validate_review_payload()', () {
    expect(validateReviewDraft(stars: 0), contains('stars'));
    expect(validateReviewDraft(stars: 6), contains('stars'));
    expect(validateReviewDraft(stars: 3), isEmpty);
    expect(validateReviewDraft(stars: 5, comment: 'a' * 1001),
        contains('comment'));
    expect(validateReviewDraft(stars: 5, comment: 'a' * 1000), isEmpty);
    expect(formatRating(4.9), '4,9');
    expect(formatRating(5), '5,0');
  });

  test('demo repository: create once per job, pro replies once', () async {
    final DemoReviewsRepository repo = DemoReviewsRepository();
    final ProReviews before = await repo.forPro(2);
    expect(before.ratingCount, 1);
    expect(before.ratingAvg, 5.0);

    final JobReview r = await repo.create(
        jobId: 1, proUserId: 2, stars: 3, comment: '  Geç geldi  ');
    expect(r.mine, isTrue);
    expect(r.comment, 'Geç geldi');
    expect((await repo.mine()).single.jobId, 1);

    final ProReviews after = await repo.forPro(2);
    expect(after.ratingCount, 2);
    expect(after.ratingAvg, 4.0);
    expect(after.reviews.first.id, r.id, reason: 'newest first');

    await expectLater(repo.create(jobId: 1, proUserId: 2, stars: 5),
        throwsA(isA<ApiException>()));
    await expectLater(repo.create(jobId: 2, proUserId: 2, stars: 0),
        throwsA(isA<ApiException>()));

    final JobReview answered = await repo.reply(r.id, ' Özür dileriz ');
    expect(answered.reply, 'Özür dileriz');
    await expectLater(repo.reply(r.id, 'tekrar'), throwsA(isA<ApiException>()));
    await expectLater(repo.reply(r.id + 50, 'x'), throwsA(isA<ApiException>()));
    await expectLater(repo.reply(2, ''), throwsA(isA<ApiException>()));
  });

  test('ApiReviewsRepository posts create to reviews.php', () async {
    final _CannedAdapter adapter = _CannedAdapter(<String, Object?>{
      'status': 'ok',
      'review': <String, Object?>{..._reviewJson, 'mine': true},
    });
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = adapter;
    final ApiReviewsRepository repo = ApiReviewsRepository(ApiClient(dio));
    final JobReview r = await repo.create(
        jobId: 9, proUserId: 12, stars: 5, comment: ' Harika ');
    expect(r.mine, isTrue);
    expect(adapter.last!.path, kReviewsPath);
    final Map<String, Object?> body =
        (adapter.last!.data as Map<Object?, Object?>).cast<String, Object?>();
    expect(body['action'], 'create');
    expect(body['jobId'], 9);
    expect(body['stars'], 5);
    expect(body['comment'], 'Harika');
  });

  test('marketplace row carries ratingAvg/ratingCount', () {
    final MarketplaceItem m = marketplaceItemFromJson(<String, Object?>{
      'id': 1,
      'proHandle': '@a',
      'priceTl': '10',
      'ratingAvg': '4.75',
      'ratingCount': 12,
    });
    expect(m.ratingAvg, 4.75);
    expect(m.ratingCount, 12);
    expect(marketplaceItemFromJson(<String, Object?>{'id': 2}).ratingCount, 0);
  });

  test('ProProfile.fromJson reads the rating', () {
    final ProProfile p = ProProfile.fromJson(<String, Object?>{
      'userId': 3,
      'handle': '@x',
      'ratingAvg': 4.5,
      'ratingCount': '8',
    }, const []);
    expect(p.ratingAvg, 4.5);
    expect(p.ratingCount, 8);
    expect(p.copyWith(isFollowing: true).ratingCount, 8);
  });

  testWidgets(
      'releasing a job opens the review sheet; submitting shows the chip',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: JobsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Değerlendirmen · 5/5'), findsNothing);

    await tester.tap(find.text('İşi onayla, ödemeyi serbest bırak'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Onayla ve öde'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(ReviewSheet), findsOneWidget,
        reason: 'review sheet opens after the release');
    expect(find.text('Şimdi değil'), findsOneWidget, reason: 'skippable');

    final FilledButton send = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Gönder'));
    expect(send.onPressed, isNull, reason: 'no stars yet');
    await tester.tap(find.byTooltip('5 yıldız'));
    await tester.pump();
    expect(find.text('Mükemmel'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Çok temiz iş.');
    await tester.tap(find.text('Gönder'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(
        find.text('Teşekkürler, değerlendirmen kaydedildi.'), findsOneWidget);
    expect(find.text('Değerlendirmen · 5/5'), findsOneWidget);
    expect(find.text('Uzmanı değerlendir'), findsNothing);
    final Map<int, JobReview> mine = c.read(myReviewsProvider).value!;
    expect(mine[1]!.comment, 'Çok temiz iş.');
  });

  testWidgets('skipping the sheet leaves a "Uzmanı değerlendir" button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: JobsScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.tap(find.text('İşi onayla, ödemeyi serbest bırak'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Onayla ve öde'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('Şimdi değil'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(OutlinedButton, 'Uzmanı değerlendir'),
        findsOneWidget);
    expect(find.text('Değerlendirmen · 5/5'), findsNothing);
  });

  testWidgets('pro profile shows the rating and the reviews with replies',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ],
      child:
          const MaterialApp(home: ProProfileScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('4,5'), findsOneWidget, reason: '(5 + 4) / 2');
    expect(find.text('4,5 · 2 değerlendirme'), findsOneWidget);
    expect(find.text('Yorumlar'), findsOneWidget);
    expect(find.text('Zeynep K.'), findsOneWidget);
    expect(find.text('Uzmanın yanıtı'), findsOneWidget);
    expect(find.text('Teşekkürler, tekrar bekleriz.'), findsOneWidget);
    expect(find.text('Yanıtla'), findsNothing, reason: 'not the owner');
  });

  testWidgets('the pro answers a review from their own profile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Demo pro signs in as user 2; ayse.boya is demo pro 2.
    final ProviderContainer c =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(
          home: Scaffold(
              body:
                  SingleChildScrollView(child: ReviewsSection(proUserId: 2)))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Elif S.'), findsOneWidget);
    await tester.tap(find.text('Yanıtla'));
    await tester.pumpAndSettle();
    expect(find.text('Yoruma yanıt ver'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Teşekkürler Elif Hanım');
    await tester.tap(find.text('Yanıtı paylaş'));
    await tester.pumpAndSettle();
    expect(find.text('Yanıtın yayınlandı.'), findsOneWidget);
    expect(find.text('Teşekkürler Elif Hanım'), findsOneWidget);
    expect(find.text('Yanıtla'), findsNothing, reason: 'one reply only');
  });

  testWidgets(
      'UST-150 R38: 038 sheet matches ~52% height, keyboard, cancel, owner guard & avatar fallback',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Non-owner customer cannot see Yanıtla (ownership check preserved).
    final ProviderContainer customerC =
        (await tester.runAsync(() => _signedIn('5321234567')))!;
    addTearDown(customerC.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: customerC,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ReviewsSection(proUserId: 2)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Yanıtla'), findsNothing);

    // Owner opens 038 sheet at 390x844, checks ~52% height, avatar fallback, Vazgeç & keyboard.
    final ProviderContainer ownerC =
        (await tester.runAsync(() => _signedIn('5551234567')))!;
    addTearDown(ownerC.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: ownerC,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ReviewsSection(proUserId: 2)),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Yanıtla'));
    await tester.pumpAndSettle();
    expect(find.text('Yoruma yanıt ver'), findsOneWidget);
    expect(find.text('E'), findsOneWidget, reason: 'monogram fallback for Elif S.');

    final double sheetHeight =
        tester.getSize(find.byType(BottomSheet)).height;
    expect(sheetHeight / 844, inInclusiveRange(0.49, 0.56),
        reason: '038 panel ~52% of 844px viewport');

    // Keyboard open does not overflow.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    // Vazgeç cancels without saving a reply.
    await tester.enterText(find.byType(TextField), 'Yarım kaldı');
    await tester.tap(find.byKey(const Key('review-reply-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Yoruma yanıt ver'), findsNothing);
    expect(find.text('Yarım kaldı'), findsNothing);
    expect(find.text('Yanıtla'), findsOneWidget);
  });
}
