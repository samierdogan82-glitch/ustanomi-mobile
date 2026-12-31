import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:ustanomi_flutter/features/profile/profile_preview_screens.dart';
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
  Future<void> deletePost(String postId) async {
    calls.add('deletePost:$postId');
  }

  @override
  Future<void> updatePost(String postId,
      {required String title,
      required String description,
      required int priceKurus}) async {
    calls.add('updatePost:$postId');
  }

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
  Future<List<VideoComment>> comments(String postId) async {
    calls.add('comments:$postId');
    return const <VideoComment>[];
  }

  @override
  Future<List<VideoComment>> replies(int commentId) async {
    calls.add('replies:$commentId');
    return const <VideoComment>[];
  }

  @override
  Future<VideoComment> addComment(String postId, String body,
      {int? parentId}) async {
    calls.add('addComment:$postId');
    throw UnimplementedError();
  }

  @override
  Future<void> setCommentLike(int commentId, {required bool on}) async =>
      calls.add('setCommentLike:$commentId');
  @override
  Future<void> pinComment(int commentId, {required bool on}) async =>
      calls.add('pinComment:$commentId');
  @override
  Future<void> deleteComment(int commentId) async =>
      calls.add('deleteComment:$commentId');
  @override
  Future<List<FeedVideo>> saved() async {
    calls.add('saved');
    return const <FeedVideo>[];
  }

  @override
  Future<List<FeedVideo>> liked() async {
    calls.add('liked');
    return const <FeedVideo>[];
  }

  @override
  Future<SocialState> state(List<String> ids) async {
    calls.add('state');
    return kEmptySocialState;
  }

  @override
  Future<List<FollowUser>> followers() async {
    calls.add('followers');
    return const <FollowUser>[];
  }

  @override
  Future<List<FollowUser>> following() async {
    calls.add('following');
    return const <FollowUser>[];
  }

  @override
  Future<void> block(int userId) async => calls.add('block:$userId');
  @override
  Future<void> unblock(int userId) async => calls.add('unblock:$userId');
  @override
  Future<List<BlockedUser>> blocked() async {
    calls.add('blocked');
    return const <BlockedUser>[];
  }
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
  Future<String> transition(int jobId, String nextStatus) async {
    calls.add('transition:$jobId:$nextStatus');
    return nextStatus;
  }

  @override
  Future<void> changeVisit(EscrowJob job, VisitAction action,
      {required bool isPro, DateTime? date}) async {
    calls.add('changeVisit:${job.id}:${action.code}');
  }

  @override
  Future<void> markDone(int jobId) async {
    calls.add('markDone:$jobId');
  }

  @override
  Future<String> openDispute(int jobId,
      {required String reasonCode, required String description}) async {
    calls.add('openDispute:$jobId');
    return 'DISPUTED';
  }

  @override
  Future<void> disputeReply(int jobId, String reply) async {
    calls.add('disputeReply:$jobId');
  }

  @override
  Future<DisputeDetail> dispute(int jobId) async {
    calls.add('dispute:$jobId');
    throw UnimplementedError();
  }

  @override
  Future<JobReceipt> receipt(int jobId) async {
    calls.add('receipt:$jobId');
    throw UnimplementedError();
  }

  @override
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
      {void Function(double progress)? onProgress}) async {
    calls.add('uploadEvidence:$jobId');
    throw UnimplementedError();
  }
}

const AuthUser _customer = AuthUser(
  id: 1,
  displayName: 'Elif Kaya',
  role: 'CUSTOMER',
  handle: '@elifkaya',
);

const AuthUser _proOwner = AuthUser(
  id: 2,
  displayName: 'Emre Yılmaz',
  role: 'MASTER',
  handle: '@emreyilmaz',
  isVerifiedMaster: true,
);

const AuthUser _otherPro = AuthUser(
  id: 99,
  displayName: 'Başka Usta',
  role: 'MASTER',
  handle: '@baska.usta',
  isVerifiedMaster: true,
);

ProfilePreviewArgs _args() => const ProfilePreviewArgs(
      customerUserId: 1,
      customerName: 'Elif Kaya',
      customerHandle: '@elifkaya',
      customerSubtitle: 'Müşteri hesabı · Selçuklu',
      proUserId: 2,
      proName: 'Emre Yılmaz',
      proHandle: '@emreyilmaz',
      proSubtitle: 'Usta hesabı · Marangoz',
      totalPostsCount: 12,
      draftsCount: 2,
      posts: <SyntheticProfilePost>[
        SyntheticProfilePost(
          id: 'p1',
          ownerUserId: 2,
          title: 'Dolap montajı',
          captionSummary: 'Dolap kapakları',
          likesCount: 412,
          viewsCount: 141,
          assetPath: 'assets/brand/ustanomi_sample_dolap.png',
          linkedJobCode: 'US-2048',
        ),
        SyntheticProfilePost(
          id: 'p2',
          ownerUserId: 2,
          title: 'Kapak ayarı',
          captionSummary: 'Menteşe ayarı',
          likesCount: 198,
          viewsCount: 312,
          assetPath: 'assets/brand/ustanomi_hero_marangoz.png',
          linkedJobCode: 'US-2047',
        ),
      ],
      preservedJobs: <EscrowJob>[
        EscrowJob(
          id: 2048,
          requestCode: 'US-2048',
          customerId: 1,
          masterId: 2,
          category: 'Mobilya Montaj',
          city: 'Konya',
          district: 'Selçuklu',
          title: 'Dolap montajı',
          description: 'Üç kapak montajı.',
          amountKurus: 250000,
          escrowStatus: 'COMPLETED',
          paymentReference: 'US-2048',
          proName: 'Emre Yılmaz',
          proHandle: 'emre.marangoz',
          customerName: 'Elif Kaya',
        ),
      ],
    );

Widget _wrap(
  Widget home, {
  required _RecordingSocialRepository socialRepo,
  required _RecordingAccountRepository accountRepo,
  required _RecordingJobsRepository jobsRepo,
  AuthUser? user,
  _FixedAuthController? authController,
  bool localSample = true,
}) {
  return ProviderScope(
    key: UniqueKey(),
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
      home: home,
    ),
  );
}

void main() {
  test(
      '088-093 pure guards enforce guest gate, customer/pro separation, draft privacy & owner-only post management',
      () {
    const AuthState guest = AuthState();
    const AuthState customer =
        AuthState(step: OtpStep.verified, user: _customer);
    const AuthState proOwner =
        AuthState(step: OtpStep.verified, user: _proOwner);
    const AuthState otherPro =
        AuthState(step: OtpStep.verified, user: _otherPro);
    final SyntheticProfilePost p1 = _args().posts.first;

    expect(routeRequiresAuth(kProfilePreviewGuestPath), isFalse);
    expect(routeRequiresAuth(kProfilePreviewCustomerPath), isTrue);
    expect(routeRequiresAuth(kProfilePreviewProPath), isTrue);
    expect(routeRequiresAuth(kProfilePreviewPostsPath), isTrue);

    expect(canAccessPersonalProfile088(guest), isFalse);
    expect(canOpenCustomerProfile089(guest), isFalse);
    expect(canOpenCustomerProfile089(customer), isTrue);
    expect(canOpenCustomerProfile089(proOwner), isFalse);

    expect(canOpenProDashboard090(customer), isFalse);
    expect(canOpenProDashboard090(proOwner), isTrue);

    expect(canViewDrafts091(auth: guest, ownerUserId: 2), isFalse);
    expect(canViewDrafts091(auth: customer, ownerUserId: 2), isFalse);
    expect(canViewDrafts091(auth: otherPro, ownerUserId: 2), isFalse);
    expect(canViewDrafts091(auth: proOwner, ownerUserId: 2), isTrue);

    expect(canManagePost092(auth: customer, post: p1), isFalse);
    expect(canManagePost092(auth: otherPro, post: p1), isFalse);
    expect(canManagePost092(auth: proOwner, post: p1), isTrue);

    expect(
      removePostLocally093(auth: otherPro, current: _args(), postId: 'p1'),
      isNull,
    );
    final ProfilePreviewArgs? removed =
        removePostLocally093(auth: proOwner, current: _args(), postId: 'p1');
    expect(removed, isNotNull);
    expect(
        removed!.posts.map((SyntheticProfilePost p) => p.id), <String>['p2']);
    expect(removed.totalPostsCount, 11);
    expect(removed.preservedJobs.single.requestCode, 'US-2048');
    expect(removed.lastRemovedJobCode, 'US-2048');
  });

  testWidgets(
      '088 guest preview allows explore & login, blocks 089/090/091 personal routes',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    bool explored = false;
    bool signedIn = false;

    await tester.pumpWidget(
      _wrap(
        GuestProfilePreview088Screen(
          onContinueExplore: () => explored = true,
          onSignIn: () => signedIn = true,
        ),
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Misafir profili'), findsOneWidget);
    expect(find.byKey(const Key('profile-088-headline')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-088-explore-row')));
    await tester.pump();
    expect(explored, isTrue);

    await tester.tap(find.byKey(const Key('profile-088-login-cta')));
    await tester.pump();
    expect(signedIn, isTrue);

    for (final Widget guarded in <Widget>[
      CustomerProfilePreview089Screen(args: _args()),
      ProProfilePreview090Screen(args: _args()),
      MyPostsPreview091Screen(args: _args()),
    ]) {
      await tester.pumpWidget(
        _wrap(
          guarded,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('2 taslak'), findsNothing);
      expect(find.text('Taslaklar'), findsNothing);
      expect(find.textContaining('Usta panelim'), findsNothing);
      expect(
          find.byKey(const Key('profile-preview-guard-cta')), findsOneWidget);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets('089 customer vs 090 pro separation and private draft blocking',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    bool becomeProTapped = false;
    await tester.pumpWidget(
      _wrap(
        CustomerProfilePreview089Screen(
          args: _args(),
          onBecomePro: () => becomeProTapped = true,
        ),
        user: _customer,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Elif Kaya'), findsOneWidget);
    expect(find.text('Taleplerim ve teklifler'), findsOneWidget);
    expect(find.text('Aktif işlerim'), findsOneWidget);
    expect(find.text('Usta panelim'), findsNothing);
    expect(find.text('Ödeme bilgileri'), findsNothing);
    await tester.tap(find.byKey(const Key('profile-089-become-pro-cta')));
    await tester.pump();
    expect(becomeProTapped, isTrue);

    await tester.pumpWidget(
      _wrap(
        ProProfilePreview090Screen(args: _args()),
        user: _customer,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-090-role-guard')), findsOneWidget);
    expect(find.text('Usta panelim'), findsNothing);

    await tester.pumpWidget(
      _wrap(
        MyPostsPreview091Screen(args: _args()),
        user: _otherPro,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('posts-091-owner-guard')), findsOneWidget);
    expect(find.text('Taslaklar'), findsNothing);

    await tester.pumpWidget(
      _wrap(
        ProProfilePreview090Screen(args: _args()),
        user: _proOwner,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('Usta panelim'), findsOneWidget);
    expect(find.text('Gönderilerim'), findsOneWidget);
    expect(find.text('Ödeme bilgileri'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-090-posts-row')));
    await tester.pumpAndSettle();
    expect(find.text('Gönderilerim'), findsOneWidget);
    expect(find.text('12 paylaşım · 2 taslak'), findsOneWidget);
    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      '091->092->093 cancel preserves post, confirm removes locally while preserving US-2048 job, and 360x640 has no overflow',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          MyPostsPreview091Screen(args: _args()),
          user: _proOwner,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('posts-091-actions-row')));
      await tester.pumpAndSettle();
      expect(find.text('Gönderi işlemleri'), findsAtLeastNWidgets(1));
      final Size sheet092 = tester.getSize(find.byType(BottomSheet));
      expect(sheet092.height / viewport.height, inInclusiveRange(0.56, 0.88));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('post-092-close-cta')));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byKey(const Key('posts-091-tile-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();

    expect(find.text('Gönderiyi sil?'), findsOneWidget);
    expect(find.text('İş kaydı korunur'), findsOneWidget);
    await tester.tap(find.byKey(const Key('post-093-cancel-row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('posts-091-tile-p1')), findsOneWidget);
    expect(find.text('12 paylaşım · 2 taslak'), findsOneWidget);

    await tester.tap(find.byKey(const Key('posts-091-tile-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-093-confirm-cta')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('posts-091-tile-p1')), findsNothing);
    expect(find.text('11 paylaşım · 2 taslak'), findsOneWidget);
    expect(
        find.byKey(const Key('posts-091-job-preserved-label')), findsOneWidget);
    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: bare 089-091 without localSample never leak demo records',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        const CustomerProfilePreview089Screen(),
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
      ProProfilePreview090Screen(),
      MyPostsPreview091Screen(),
    ]) {
      await tester.pumpWidget(
        _wrap(
          w,
          user: _proOwner,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
          localSample: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Emre Yılmaz'), findsNothing);
      expect(find.text('12 paylaşım · 2 taslak'), findsNothing);
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
  });

  testWidgets(
      'UST150 T8A: 088-090 card bottom matches ~72-80% on 390x844 and stays overflow-free on 360x640',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 088
      await tester.pumpWidget(
        _wrap(
          const GuestProfilePreview088Screen(),
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (viewport.height >= 720) {
        final double bottom088 =
            tester.getBottomLeft(find.byKey(const Key('profile-088-card'))).dy;
        expect(bottom088 / viewport.height, inInclusiveRange(0.71, 0.81));
      }

      // 089
      await tester.pumpWidget(
        _wrap(
          CustomerProfilePreview089Screen(args: _args()),
          user: _customer,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (viewport.height >= 720) {
        final double bottom089 =
            tester.getBottomLeft(find.byKey(const Key('profile-089-card'))).dy;
        expect(bottom089 / viewport.height, inInclusiveRange(0.72, 0.82));
      }

      // 090
      await tester.pumpWidget(
        _wrap(
          ProProfilePreview090Screen(args: _args()),
          user: _proOwner,
          socialRepo: socialRepo,
          accountRepo: accountRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (viewport.height >= 720) {
        final double bottom090 =
            tester.getBottomLeft(find.byKey(const Key('profile-090-card'))).dy;
        expect(bottom090 / viewport.height, inInclusiveRange(0.72, 0.82));
      }
    }

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'UST150 T8B: 091 p2 -> 092 -> 093 invalidates and closes stale modal on A->B and A->B->A switch without deleting p2',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    // 1) A -> B while 093 dialog is open on p2
    final _FixedAuthController ctrlAB = _FixedAuthController(_proOwner);
    await tester.pumpWidget(
      _wrap(
        MyPostsPreview091Screen(args: _args()),
        authController: ctrlAB,
        socialRepo: socialRepo,
        accountRepo: accountRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('posts-091-tile-p2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();
    expect(find.text('Gönderiyi sil?'), findsOneWidget);

    // Account switch A -> B (different pro / user): open 093 must close & remain ineffective
    ctrlAB.setAuth(const AuthState(step: OtpStep.verified, user: _otherPro));
    await tester.pumpAndSettle();
    expect(find.text('Gönderiyi sil?'), findsNothing);
    expect(find.byKey(const Key('post-093-confirm-cta')), findsNothing);
    expect(find.byKey(const Key('posts-091-owner-guard')), findsOneWidget);

    // Switch back to A -> p2 and counts must still be intact
    ctrlAB.setAuth(const AuthState(step: OtpStep.verified, user: _proOwner));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('posts-091-tile-p2')), findsOneWidget);
    expect(find.text('12 paylaşım · 2 taslak'), findsOneWidget);
    expect(
        find.byKey(const Key('posts-091-job-preserved-label')), findsNothing);

    // 2) A -> B -> A synchronously in the same frame while 093 is open on p2
    await tester.tap(find.byKey(const Key('posts-091-tile-p2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();
    expect(find.text('Gönderiyi sil?'), findsOneWidget);

    ctrlAB.setAuth(const AuthState(step: OtpStep.verified, user: _customer));
    ctrlAB.setAuth(const AuthState(step: OtpStep.verified, user: _proOwner));
    await tester.pumpAndSettle();

    expect(find.text('Gönderiyi sil?'), findsNothing);
    expect(find.byKey(const Key('post-093-confirm-cta')), findsNothing);
    expect(find.byKey(const Key('posts-091-tile-p2')), findsOneWidget);
    expect(find.text('12 paylaşım · 2 taslak'), findsOneWidget);
    expect(
        find.byKey(const Key('posts-091-job-preserved-label')), findsNothing);

    // 3) A -> B -> A while 092 sheet is open on p2
    await tester.tap(find.byKey(const Key('posts-091-tile-p2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('post-092-sheet-surface')), findsOneWidget);

    ctrlAB.setAuth(const AuthState()); // guest
    ctrlAB.setAuth(const AuthState(step: OtpStep.verified, user: _proOwner));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('post-092-sheet-surface')), findsNothing);
    expect(find.byKey(const Key('posts-091-tile-p2')), findsOneWidget);

    // 4) Normal fresh selection after switch: cancel keeps p2, fresh confirm deletes p2 & keeps US-2047
    await tester.tap(find.byKey(const Key('posts-091-tile-p2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-093-cancel-row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('posts-091-tile-p2')), findsOneWidget);
    expect(find.text('12 paylaşım · 2 taslak'), findsOneWidget);

    await tester.tap(find.byKey(const Key('posts-091-tile-p2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-092-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('post-093-confirm-cta')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('posts-091-tile-p2')), findsNothing);
    expect(find.text('11 paylaşım · 2 taslak'), findsOneWidget);
    expect(find.text('İş kaydı (US-2047) korundu.'), findsOneWidget);

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'UST150 T8D: 088 renders back arrow (never home icon), pops on safe history, falls back to /feed at root without skipping login',
      (WidgetTester tester) async {
    final _RecordingSocialRepository socialRepo = _RecordingSocialRepository();
    final _RecordingAccountRepository accountRepo =
        _RecordingAccountRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    Widget buildRouterApp(GoRouter router) => ProviderScope(
          key: UniqueKey(),
          overrides: <Object>[
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
            authControllerProvider
                .overrideWith(() => _FixedAuthController(null)),
            socialRepositoryProvider.overrideWithValue(socialRepo),
            accountRepositoryProvider.overrideWithValue(accountRepo),
            jobsRepositoryProvider.overrideWithValue(jobsRepo),
            localSampleMediaProvider.overrideWithValue(true),
          ].cast(),
          child: MaterialApp.router(
            theme: buildUstanomiTheme(),
            routerConfig: router,
          ),
        );

    // Route 1: Safe history (/explore -> push /profile/preview/guest -> back arrow returns to /explore)
    final GoRouter historyRouter = GoRouter(
      initialLocation: '/explore',
      routes: <RouteBase>[
        GoRoute(
          path: '/feed',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('FEED_GUEST_ROUTE'))),
        ),
        GoRoute(
          path: '/explore',
          builder: (BuildContext ctx, __) => Scaffold(
            body: Center(
              child: FilledButton(
                key: const Key('test-go-088'),
                onPressed: () => ctx.push(kProfilePreviewGuestPath),
                child: const Text('EXPLORE_ROUTE'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: kProfilePreviewGuestPath,
          builder: (_, __) => const GuestProfilePreview088Screen(),
        ),
      ],
    );

    await tester.pumpWidget(buildRouterApp(historyRouter));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('test-go-088')));
    await tester.pumpAndSettle();

    expect(find.text('Misafir profili'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.home_outlined),
      ),
      findsNothing,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('EXPLORE_ROUTE'), findsOneWidget);

    // Route 2: Root with no history (/profile/preview/guest -> back arrow goes to guest /feed, login not skipped)
    final GoRouter rootRouter = GoRouter(
      initialLocation: kProfilePreviewGuestPath,
      redirect: (_, GoRouterState st) => appRedirect(const AuthState(), st.uri),
      routes: <RouteBase>[
        GoRoute(
          path: '/feed',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('FEED_GUEST_ROUTE'))),
        ),
        GoRoute(
          path: '/login',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('LOGIN_ROUTE'))),
        ),
        GoRoute(
          path: kProfilePreviewGuestPath,
          builder: (_, __) => const GuestProfilePreview088Screen(),
        ),
        GoRoute(
          path: kProfilePreviewCustomerPath,
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('CUSTOMER_ROUTE'))),
        ),
      ],
    );

    await tester.pumpWidget(buildRouterApp(rootRouter));
    await tester.pumpAndSettle();

    expect(find.text('Misafir profili'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.home_outlined),
      ),
      findsNothing,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.arrow_back),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('FEED_GUEST_ROUTE'), findsOneWidget);

    // Login is still not skipped on protected routes
    rootRouter.go(kProfilePreviewCustomerPath);
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_ROUTE'), findsOneWidget);

    expect(socialRepo.calls, isEmpty);
    expect(accountRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });
}
