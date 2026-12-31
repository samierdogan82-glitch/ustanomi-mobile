import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';
import 'package:ustanomi_flutter/features/profile/account_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_edit_preview_screens.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(this._user);
  final AuthUser? _user;

  @override
  AuthState build() => _user == null
      ? const AuthState()
      : AuthState(step: OtpStep.verified, user: _user);

  void setAuth(AuthState next) {
    state = next;
  }
}

class _RecordingSocialRepository implements SocialRepository {
  final List<String> calls = <String>[];

  @override
  Future<void> deletePost(String postId) async =>
      calls.add('deletePost:$postId');
  @override
  Future<void> updatePost(String postId,
          {required String title,
          required String description,
          required int priceKurus}) async =>
      calls.add('updatePost:$postId');
  @override
  Future<ProProfile> profile(String handle) async {
    calls.add('profile:$handle');
    throw UnimplementedError();
  }

  @override
  Future<void> setLike(String postId, {required bool on}) async =>
      calls.add('setLike:$postId');
  @override
  Future<void> setSave(String postId, {required bool on}) async =>
      calls.add('setSave:$postId');
  @override
  Future<void> setFollow(int proUserId, {required bool on}) async =>
      calls.add('setFollow:$proUserId');
  @override
  Future<List<VideoComment>> comments(String postId) async =>
      const <VideoComment>[];
  @override
  Future<List<VideoComment>> replies(int commentId) async =>
      const <VideoComment>[];
  @override
  Future<VideoComment> addComment(String postId, String body,
          {int? parentId}) async =>
      throw UnimplementedError();
  @override
  Future<void> setCommentLike(int commentId, {required bool on}) async {}
  @override
  Future<void> pinComment(int commentId, {required bool on}) async {}
  @override
  Future<void> deleteComment(int commentId) async {}
  @override
  Future<List<FeedVideo>> saved() async => const <FeedVideo>[];
  @override
  Future<List<FeedVideo>> liked() async => const <FeedVideo>[];
  @override
  Future<SocialState> state(List<String> ids) async => kEmptySocialState;
  @override
  Future<List<FollowUser>> followers() async => const <FollowUser>[];
  @override
  Future<List<FollowUser>> following() async => const <FollowUser>[];
  @override
  Future<void> block(int userId) async {}
  @override
  Future<void> unblock(int userId) async {}
  @override
  Future<List<BlockedUser>> blocked() async => const <BlockedUser>[];
}

class _RecordingAccountRepository implements AccountRepository {
  final List<String> calls = <String>[];

  @override
  Future<String> deleteAccount() async {
    calls.add('deleteAccount');
    return 'deleted';
  }
}

class _RecordingJobsRepository implements JobsRepository {
  final List<String> calls = <String>[];

  @override
  Future<List<EscrowJob>> myJobs() async {
    calls.add('myJobs');
    return const <EscrowJob>[];
  }

  @override
  Future<String> transition(int jobId, String nextStatus) async => nextStatus;
  @override
  Future<void> changeVisit(EscrowJob job, VisitAction action,
      {required bool isPro, DateTime? date}) async {}
  @override
  Future<void> markDone(int jobId) async {}
  @override
  Future<String> openDispute(int jobId,
          {required String reasonCode, required String description}) async =>
      'DISPUTED';
  @override
  Future<void> disputeReply(int jobId, String reply) async {}
  @override
  Future<DisputeDetail> dispute(int jobId) async => throw UnimplementedError();
  @override
  Future<JobReceipt> receipt(int jobId) async => throw UnimplementedError();
  @override
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
          {void Function(double progress)? onProgress}) async =>
      throw UnimplementedError();
}

const AuthUser _customer = AuthUser(
  id: 1,
  displayName: 'Elif Kaya',
  role: 'CUSTOMER',
  handle: '@elifkaya',
);

const AuthUser _pro = AuthUser(
  id: 2,
  displayName: 'Emre Yılmaz',
  role: 'MASTER',
  handle: '@emreyilmaz',
  isVerifiedMaster: true,
);

Widget _wrap(
  Widget child, {
  required _RecordingSocialRepository socialRepo,
  required _RecordingAccountRepository accountRepo,
  required _RecordingJobsRepository jobsRepo,
  AuthUser? user,
  _FixedAuthController? authController,
  bool localSample = true,
}) {
  return ProviderScope(
    overrides: <Object>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      authControllerProvider
          .overrideWith(() => authController ?? _FixedAuthController(user)),
      socialRepositoryProvider.overrideWithValue(socialRepo),
      accountRepositoryProvider.overrideWithValue(accountRepo),
      jobsRepositoryProvider.overrideWithValue(jobsRepo),
      localSampleMediaProvider.overrideWithValue(localSample),
    ].cast(),
    child: MaterialApp(
      theme: buildUstanomiTheme(),
      home: child,
    ),
  );
}

void main() {
  test(
      '094-097 pure guards enforce separate checks, no private leak, separate scope & price unit',
      () {
    const AuthState proAuth = AuthState(step: OtpStep.verified, user: _pro);

    // 094: identity, trade doc, payout readiness are independent checks
    expect(routeRequiresAuth(kProfilePreviewVerificationPath), isTrue);
    expect(routeRequiresAuth(kProfilePreviewEditPath), isTrue);
    expect(routeRequiresAuth(kProfilePreviewServicesPath), isTrue);

    expect(
      canOpenProPanelFrom094(
        proAuth,
        const VerificationStatus094Data(
          proHeaderLabel: 'Emre',
          identityVerified: true,
          tradeDocReviewed: true,
          payoutProfileReady: false,
        ),
      ),
      isFalse,
    );
    expect(
      canOpenProPanelFrom094(
        proAuth,
        const VerificationStatus094Data(
          proHeaderLabel: 'Emre',
          identityVerified: true,
          tradeDocReviewed: true,
          payoutProfileReady: true,
        ),
      ),
      isTrue,
    );

    // 095: IBAN, 11-digit TCKN & document keywords blocked from public profile
    const PublicProfile095Data clean = PublicProfile095Data(
      ownerUserId: 2,
      avatarAsset: 'assets/brand/ustanomi_sample_elif.png',
      displayName: 'Elif Kaya',
      handle: '@elifkaya',
      location: 'Selçuklu',
      bio: 'Fotoğraf ve tasarım.',
    );
    expect(validatePublicProfile095(clean), isNotNull);
    expect(
      validatePublicProfile095(
        clean.copyWith(bio: 'IBAN TR330006100519786457841326'),
      ),
      isNull,
    );
    expect(
      validatePublicProfile095(clean.copyWith(bio: 'TCKN 12345678901')),
      isNull,
    );

    // 096 & 097: service scope separate from price & unit formatting explicit
    const ServicePriceItem097 perUnit = ServicePriceItem097(
      id: 'p1',
      serviceName: 'Menteşe ayarı',
      amountTl: 650,
      unit: PriceUnit097.perUnit,
      showAsStartingPrice: false,
    );
    expect(perUnit.formattedSubtitle, '650 TL · Birim başına');
    const ServicePriceItem097 perJob = ServicePriceItem097(
      id: 'p2',
      serviceName: 'Menteşe ayarı',
      amountTl: 650,
      unit: PriceUnit097.perJob,
      showAsStartingPrice: true,
    );
    expect(perJob.formattedSubtitle, '650 TL’den itibaren · İş başına');
  });

  testWidgets(
      '094 verification separates checks & ->055 on 390x844 and 360x640 with zero repo calls',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool openedPanel = false;
      await tester.pumpWidget(
        _wrap(
          VerificationStatusPreview094Screen(
            onOpenPanel: () => openedPanel = true,
          ),
          user: _pro,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Kimlik onaylandı'), findsOneWidget);
      expect(find.text('Meslek belgesi incelendi'), findsOneWidget);
      expect(find.text('Ödeme profili kayıtlı'), findsOneWidget);
      expect(find.text('İşçilik garantisi anlamına gelmez.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('verify-094-open-panel-cta')));
      await tester.pumpAndSettle();
      expect(openedPanel, isTrue);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      '095 blocks private doc leak, cancel leaves unchanged, account switch drops draft on 390x844 & 360x640',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FixedAuthController ctrl = _FixedAuthController(_customer);
      PublicProfile095Data? savedProfile;

      await tester.pumpWidget(
        _wrap(
          EditProfilePreview095Screen(
            onSaved: (PublicProfile095Data d) => savedProfile = d,
          ),
          authController: ctrl,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Edit Hakkımda with private IBAN -> blocked on Kaydet
      await tester.ensureVisible(find.byKey(const Key('edit-095-bio-card')));
      await tester.tap(find.byKey(const Key('edit-095-bio-card')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-095-dialog-input-Hakkımda')),
        'IBAN TR330006100519786457841326',
      );
      await tester.tap(find.byKey(const Key('edit-095-dialog-apply')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit-095-save-cta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('edit-095-privacy-error')), findsOneWidget);
      expect(savedProfile, isNull);

      // Account switch A -> B -> A must drop dirty draft and re-seed cleanly!
      ctrl.setAuth(const AuthState()); // guest
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('edit-095-guest-guard')), findsOneWidget);

      ctrl.setAuth(const AuthState(step: OtpStep.verified, user: _customer));
      await tester.pumpAndSettle();
      expect(find.text('Fotoğraf ve tasarım.'), findsOneWidget);
      expect(find.byKey(const Key('edit-095-privacy-error')), findsNothing);

      // Edit location -> cancel back arrow leaves savedProfile == null
      await tester
          .ensureVisible(find.byKey(const Key('edit-095-location-card')));
      await tester.tap(find.byKey(const Key('edit-095-location-card')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-095-dialog-input-Konum')),
        'Meram',
      );
      await tester.tap(find.byKey(const Key('edit-095-dialog-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Selçuklu'), findsOneWidget);
      expect(savedProfile, isNull);

      // Clean save emits validated public data -> 089
      await tester.tap(find.byKey(const Key('edit-095-save-cta')));
      await tester.pumpAndSettle();
      expect(savedProfile?.displayName, 'Elif Kaya');
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'P095 095 rejects spaced/hyphenated TR IBAN & Vergi levhasi across 4 text fields and allows ordinary Turkish text/hours/counts on 360x640 & 390x844',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    Future<void> setFieldAndSave(
      String cardKey,
      String dialogLabel,
      String value,
    ) async {
      await tester.ensureVisible(find.byKey(Key(cardKey)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(cardKey)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(Key('edit-095-dialog-input-$dialogLabel')),
        value,
      );
      await tester.tap(find.byKey(const Key('edit-095-dialog-apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit-095-save-cta')));
      await tester.pumpAndSettle();
    }

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PublicProfile095Data? savedProfile;

      await tester.pumpWidget(
        _wrap(
          EditProfilePreview095Screen(
            onSaved: (PublicProfile095Data d) => savedProfile = d,
          ),
          user: _customer,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 1) Hakkımda: spaced & hyphenated TR IBAN + "Vergi levhası: TEST" must all be rejected
      for (final String badBio in const <String>[
        'TR 33 0006 1005 1978 6457 8413 26',
        'TR33-0006-1005-1978-6457-8413-26',
        'Vergi levhası: TEST',
      ]) {
        await setFieldAndSave('edit-095-bio-card', 'Hakkımda', badBio);
        expect(find.byKey(const Key('edit-095-privacy-error')), findsOneWidget,
            reason: 'Expected privacy error for bio="$badBio" at $viewport');
        expect(savedProfile, isNull,
            reason:
                'Expected onSaved not called for bio="$badBio" at $viewport');
      }

      // Restore clean bio before checking the remaining 3 fields individually
      await setFieldAndSave('edit-095-bio-card', 'Hakkımda', 'Temiz not.');
      expect(savedProfile?.bio, 'Temiz not.');
      savedProfile = null;

      // 2) Ad soyad invalid
      await setFieldAndSave(
        'edit-095-name-card',
        'Ad soyad',
        'Elif TR33-0006-1005-1978-6457-8413-26',
      );
      expect(find.byKey(const Key('edit-095-privacy-error')), findsOneWidget);
      expect(savedProfile, isNull);
      await setFieldAndSave('edit-095-name-card', 'Ad soyad', 'Zeynep Yıldız');
      expect(savedProfile?.displayName, 'Zeynep Yıldız');
      savedProfile = null;

      // 3) Kullanıcı adı invalid
      await setFieldAndSave(
        'edit-095-handle-card',
        'Kullanıcı adı',
        '@vergi_levhasi',
      );
      expect(find.byKey(const Key('edit-095-privacy-error')), findsOneWidget);
      expect(savedProfile, isNull);
      await setFieldAndSave(
        'edit-095-handle-card',
        'Kullanıcı adı',
        '@zeynep_tasarim',
      );
      expect(savedProfile?.handle, '@zeynep_tasarim');
      savedProfile = null;

      // 4) Konum invalid
      await setFieldAndSave(
        'edit-095-location-card',
        'Konum',
        'Selçuklu · 123 456 789 01',
      );
      expect(find.byKey(const Key('edit-095-privacy-error')), findsOneWidget);
      expect(savedProfile, isNull);

      // Ordinary Turkish text, hours & counts across all 4 fields must pass
      await setFieldAndSave(
        'edit-095-location-card',
        'Konum',
        'Konya, Selçuklu · 3. Sokak No: 12',
      );
      savedProfile = null;
      await setFieldAndSave(
        'edit-095-bio-card',
        'Hakkımda',
        '09.00 - 18.00 arası 3 adet özel dolap, 15 yıl deneyim.',
      );
      expect(savedProfile?.displayName, 'Zeynep Yıldız');
      expect(savedProfile?.handle, '@zeynep_tasarim');
      expect(savedProfile?.location, 'Konya, Selçuklu · 3. Sokak No: 12');
      expect(
        savedProfile?.bio,
        '09.00 - 18.00 arası 3 adet özel dolap, 15 yıl deneyim.',
      );
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      '096 & 097 separate scope from price, unit explicit, cancel no-op, account switch drops open 097 sheet on 390x844 & 360x640',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FixedAuthController ctrl = _FixedAuthController(_pro);
      ProServices096Data? savedServices;

      await tester.pumpWidget(
        _wrap(
          EditServicesPreview096Screen(
            onSaved: (ProServices096Data d) => savedServices = d,
          ),
          authController: ctrl,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Yılmaz Ahşap'), findsOneWidget);
      expect(find.text('Marangoz'), findsOneWidget);

      // Scroll to add-price row and open 097
      await tester
          .ensureVisible(find.byKey(const Key('services-096-add-price-row')));
      await tester.tap(find.byKey(const Key('services-096-add-price-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('price-097-sheet-surface')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Session switch A -> B -> A while 097 is open closes 097 and drops addition!
      ctrl.setAuth(const AuthState(step: OtpStep.verified, user: _customer));
      ctrl.setAuth(const AuthState(step: OtpStep.verified, user: _pro));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('price-097-sheet-surface')), findsNothing);
      expect(find.text('Menteşe ayarı'), findsNothing);

      // Fresh open 097 -> cycle unit -> Birim başına -> add to 096 -> verify unit & save -> 090
      await tester
          .ensureVisible(find.byKey(const Key('services-096-add-price-row')));
      await tester.tap(find.byKey(const Key('services-096-add-price-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('price-097-unit-row')));
      await tester.pumpAndSettle();
      expect(find.text('Birim başına'), findsOneWidget);

      await tester.tap(find.byKey(const Key('price-097-add-cta')));
      await tester.pumpAndSettle();
      expect(find.text('Menteşe ayarı'), findsOneWidget);
      expect(find.text('650 TL’den itibaren · Birim başına'), findsOneWidget);

      await tester.tap(find.byKey(const Key('services-096-save-cta')));
      await tester.pumpAndSettle();
      expect(savedServices?.priceItems.length, 2);
      expect(savedServices?.priceItems.last.unit, PriceUnit097.perUnit);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'P097 097 rejects decimals, negatives & malformed groups, blocks fallback add with old amount, accepts 2.500 & keeps unit/cancel on 360x640 & 390x844',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    Future<void> setAmountAndApply(String value, {bool cancel = false}) async {
      await tester.ensureVisible(find.byKey(const Key('price-097-amount-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('price-097-amount-row')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('price-097-amount-input')),
        value,
      );
      await tester.tap(
        find.byKey(
            Key(cancel ? 'price-097-dialog-cancel' : 'price-097-dialog-apply')),
      );
      await tester.pumpAndSettle();
    }

    for (final Size viewport in const <Size>[Size(360, 640), Size(390, 844)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ProServices096Data? savedServices;

      await tester.pumpWidget(
        _wrap(
          EditServicesPreview096Screen(
            onSaved: (ProServices096Data d) => savedServices = d,
          ),
          user: _pro,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester
          .ensureVisible(find.byKey(const Key('services-096-add-price-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('services-096-add-price-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('price-097-sheet-surface')), findsOneWidget);

      // Cycle unit: İş başına -> Birim başına -> Saatlik
      await tester.ensureVisible(find.byKey(const Key('price-097-unit-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('price-097-unit-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('price-097-unit-row')));
      await tester.pumpAndSettle();
      expect(find.text('Saatlik'), findsOneWidget);

      // Invalid whole-TL inputs must be explicitly rejected and must block adding with old 650 TL
      for (final String badAmount in const <String>[
        '99,99',
        '99.99',
        '-250',
        '1.25.0',
        '2..500',
        '0',
        'abc',
      ]) {
        await setAmountAndApply(badAmount);
        expect(find.text('9999 TL'), findsNothing,
            reason: 'Fractional $badAmount became 9999 TL at $viewport');
        expect(find.byKey(const Key('price-097-error')), findsOneWidget,
            reason: 'Expected error for amount="$badAmount" at $viewport');

        await tester.tap(find.byKey(const Key('price-097-add-cta')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('price-097-sheet-surface')), findsOneWidget,
            reason: 'Sheet must not add old amount on invalid="$badAmount"');
        expect(find.byKey(const Key('price-097-error')), findsOneWidget);
      }

      // Valid Turkish grouped whole TL: 2.500 -> 2500 TL
      await setAmountAndApply('2.500');
      expect(find.byKey(const Key('price-097-error')), findsNothing);
      expect(find.text('2500 TL'), findsOneWidget);
      expect(find.text('Saatlik'), findsOneWidget);

      // Cancel inside amount dialog keeps 2500 TL intact
      await setAmountAndApply('99,99', cancel: true);
      expect(find.byKey(const Key('price-097-error')), findsNothing);
      expect(find.text('2500 TL'), findsOneWidget);
      expect(find.text('Saatlik'), findsOneWidget);

      // Now add cleanly -> 096 shows formatted 2.500 TL with preserved Saatlik unit
      await tester.tap(find.byKey(const Key('price-097-add-cta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('price-097-sheet-surface')), findsNothing);
      expect(find.text('2.500 TL’den itibaren · Saatlik'), findsOneWidget);

      await tester
          .ensureVisible(find.byKey(const Key('services-096-save-cta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('services-096-save-cta')));
      await tester.pumpAndSettle();
      expect(savedServices?.priceItems.length, 2);
      expect(savedServices?.priceItems.last.amountTl, 2500);
      expect(savedServices?.priceItems.last.unit, PriceUnit097.hourly);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: bare 094-096 without localSample never leak demo records',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        const EditProfilePreview095Screen(),
        user: _customer,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
        localSample: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Elif Kaya'), findsNothing);

    for (final Widget w in const <Widget>[
      VerificationStatusPreview094Screen(),
      EditServicesPreview096Screen(),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _wrap(
          w,
          user: _pro,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
          localSample: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Emre Yılmaz · Usta hesabı'), findsNothing);
      expect(find.text('Yılmaz Ahşap'), findsNothing);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });
}
