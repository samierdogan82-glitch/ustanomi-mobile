import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/messages/messages_preview_screens.dart';
import 'package:ustanomi_flutter/features/profile/account_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_preview_screens.dart';
import 'package:ustanomi_flutter/features/profile/settings_preview_screens.dart';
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
  Future<ProProfile> profile(String handle) async => throw UnimplementedError();
  @override
  Future<void> setLike(String postId, {required bool on}) async {}
  @override
  Future<void> setSave(String postId, {required bool on}) async {}
  @override
  Future<void> setFollow(int proUserId, {required bool on}) async {}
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

const AuthUser _kCustomerUser = AuthUser(
  id: 201,
  displayName: 'Elif Kaya',
  handle: '@elif.kaya',
  role: 'CUSTOMER',
);

const AuthUser _kProUser = AuthUser(
  id: 101,
  displayName: 'Emre Yılmaz',
  handle: '@emre.marangoz',
  role: 'MASTER',
  isVerifiedMaster: true,
);

Widget _wrapWithSize(
  Widget child, {
  required _FixedAuthController authController,
  required _RecordingSocialRepository socialRepo,
  required _RecordingAccountRepository accountRepo,
  bool localSampleMedia = false,
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: <Object>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      authControllerProvider.overrideWith(() => authController),
      socialRepositoryProvider.overrideWithValue(socialRepo),
      accountRepositoryProvider.overrideWithValue(accountRepo),
      localSampleMediaProvider.overrideWithValue(localSampleMedia),
    ].cast(),
    child: MaterialApp(
      theme: buildUstanomiTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child,
      ),
    ),
  );
}

void main() {
  test('route guards protect 098-104 preview settings routes from guests', () {
    expect(routeRequiresAuth(kSettingsPreviewPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewNotificationsPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewBlockedPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewAccountSwitchPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewAddAccountPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewLogoutPath), isTrue);
    expect(routeRequiresAuth(kSettingsPreviewDeletePath), isTrue);
    expect(
      appRedirect(const AuthState(), Uri.parse(kSettingsPreviewPath)),
      startsWith('/login?from='),
    );
    expect(
      appRedirect(
        const AuthState(
          step: OtpStep.verified,
          user: _kCustomerUser,
          suspendedReason: 'İnceleme',
        ),
        Uri.parse(kSettingsPreviewPath),
      ),
      kSuspendedPath,
    );
  });

  test(
      'pure domain rules enforce explicit unblock, separate consent, and switch reset',
      () {
    const AuthState authed =
        AuthState(step: OtpStep.verified, user: _kCustomerUser);
    const AuthState guest = AuthState();

    // 099: transactional & marketing maps are separated.
    const NotificationPrefs099Data prefs = NotificationPrefs099Data();
    expect(hasSeparateMarketingConsent099(prefs), isTrue);
    expect(prefs.transactionalMap.values.every((bool v) => v), isTrue);
    expect(prefs.marketingMap.values.every((bool v) => !v), isTrue);

    // 100: unblock fails without explicit confirmation or valid session.
    final BlockedUsers100Data demoBlocked = BlockedUsers100Data.demo();
    expect(
      unblockUserExplicitly100(
        auth: authed,
        current: demoBlocked,
        userId: 101,
        userConfirmed: false,
      ),
      isNull,
    );
    expect(
      unblockUserExplicitly100(
        auth: guest,
        current: demoBlocked,
        userId: 101,
        userConfirmed: true,
      ),
      isNull,
    );
    final BlockedUsers100Data? unblocked = unblockUserExplicitly100(
      auth: authed,
      current: demoBlocked,
      userId: 101,
      userConfirmed: true,
    );
    expect(unblocked, isNotNull);
    expect(unblocked!.users, isEmpty);

    // 101: switching account clears previous private data.
    final AccountSwitch101Result? switched = switchAccountLocally101(
      auth: authed,
      accounts: DeviceAccount101.demoList(),
      targetUserId: 101,
    );
    expect(switched, isNotNull);
    expect(switched!.clearedPreviousPrivateData, isTrue);
    expect(switched.selectedAccount.userId, 101);
    expect(
      switched.accounts.where((DeviceAccount101 a) => a.isActive).single.userId,
      101,
    );
  });

  testWidgets(
      '098 settings renders all 7 entries on 360x640 and 390x844 with zero repo calls',
      (WidgetTester tester) async {
    for (final Size sz in const <Size>[Size(360, 640), Size(390, 844)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
      final _RecordingSocialRepository social = _RecordingSocialRepository();
      final _RecordingAccountRepository account = _RecordingAccountRepository();

      await tester.pumpWidget(_wrapWithSize(
        const SettingsPreview098Screen(),
        authController: auth,
        socialRepo: social,
        accountRepo: account,
        size: sz,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Ayarlar'), findsOneWidget);
      expect(find.text('Hesap ve gizlilik'), findsOneWidget);
      expect(
          find.byKey(const Key('settings-098-account-switch')), findsOneWidget);
      expect(
          find.byKey(const Key('settings-098-notifications')), findsOneWidget);
      expect(find.byKey(const Key('settings-098-appearance')), findsOneWidget);
      expect(find.byKey(const Key('settings-098-blocked')), findsOneWidget);
      expect(find.byKey(const Key('settings-098-legal')), findsOneWidget);
      expect(find.byKey(const Key('settings-098-logout')), findsOneWidget);
      expect(
          find.byKey(const Key('settings-098-delete-account')), findsOneWidget);
      expect(find.byKey(const Key('settings-098-back-arrow')), findsOneWidget);
      expect(
          find.byKey(const Key('settings-098-back-profile')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(social.calls, isEmpty);
      expect(account.calls, isEmpty);
    }
  });

  testWidgets(
      '099 separates marketing consent from transactional alerts and resets on session switch',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    NotificationPrefs099Data? saved;

    await tester.pumpWidget(_wrapWithSize(
      NotificationPrefsPreview099Screen(
        onSaved: (NotificationPrefs099Data p) => saved = p,
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));
    await tester.pumpAndSettle();

    // Marketing switch starts OFF while transactional switches start ON.
    Switch campaigns =
        tester.widget(find.byKey(const Key('notif-099-campaigns')));
    Switch offers = tester.widget(find.byKey(const Key('notif-099-offers')));
    expect(campaigns.value, isFalse);
    expect(offers.value, isTrue);

    await tester.tap(find.byKey(const Key('notif-099-campaigns')));
    await tester.pumpAndSettle();
    campaigns = tester.widget(find.byKey(const Key('notif-099-campaigns')));
    offers = tester.widget(find.byKey(const Key('notif-099-offers')));
    expect(campaigns.value, isTrue);
    expect(offers.value, isTrue);

    // Session switch resets unsaved marketing toggle back to default.
    auth.setAuth(const AuthState(step: OtpStep.verified, user: _kProUser));
    await tester.pumpAndSettle();
    campaigns = tester.widget(find.byKey(const Key('notif-099-campaigns')));
    expect(campaigns.value, isFalse);

    await tester.tap(find.byKey(const Key('notif-099-save')));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.campaignsAndPromos, isFalse);
    expect(saved!.newOffers, isTrue);
    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '100 blocks accidental unblock and requires explicit dialog confirmation',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    BlockedUserPreview100? unblocked;

    await tester.pumpWidget(_wrapWithSize(
      BlockedUsersPreview100Screen(
        onUnblocked: (BlockedUserPreview100 u) => unblocked = u,
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
      localSampleMedia: true,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blocked-100-user-101')), findsOneWidget);
    expect(find.byKey(const Key('blocked-100-support-row')), findsOneWidget);

    // Tap row -> opens confirmation dialog; cancel keeps user blocked.
    await tester.tap(find.byKey(const Key('blocked-100-user-101')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-confirm-dialog-101')),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('blocked-100-cancel-101')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-user-101')), findsOneWidget);
    expect(unblocked, isNull);

    // Explicit confirm removes row locally without live repo calls.
    await tester.tap(find.byKey(const Key('blocked-100-user-101')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('blocked-100-confirm-btn-101')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-empty')), findsOneWidget);
    expect(unblocked?.userId, 101);
    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '101, 102, 103, 104, 105 flows preserve logout vs delete separation and close on auth switch',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    bool loggedOut = false;
    bool deletedProceeded = false;

    await tester.pumpWidget(_wrapWithSize(
      const SettingsPreview098Screen(
        onRequestLogout: null,
        onRequestDeleteAccount: null,
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
      localSampleMedia: true,
    ));
    await tester.pumpAndSettle();

    // 101 -> 102 -> closes cleanly.
    await tester.tap(find.byKey(const Key('settings-098-account-switch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-switch-101-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-101-add-account')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-account-102-sheet')), findsOneWidget);
    expect(find.byKey(const Key('add-account-102-phone')), findsOneWidget);
    expect(find.byKey(const Key('add-account-102-apple')), findsOneWidget);

    // Session switch closes open 102 sheet automatically.
    auth.setAuth(const AuthState(step: OtpStep.verified, user: _kProUser));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-account-102-sheet')), findsNothing);

    // 103 logout cancel preserves session; confirm triggers callback without live deleteAccount.
    await tester.pumpWidget(_wrapWithSize(
      Builder(
        builder: (BuildContext ctx) => FilledButton(
          key: const Key('open-103'),
          onPressed: () => showLogoutConfirm103Dialog(
            ctx,
            onConfirmed: () => loggedOut = true,
          ),
          child: const Text('open'),
        ),
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));
    await tester.tap(find.byKey(const Key('open-103')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logout-103-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('logout-103-cancel')));
    await tester.pumpAndSettle();
    expect(loggedOut, isFalse);

    await tester.tap(find.byKey(const Key('open-103')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout-103-confirm')));
    await tester.pumpAndSettle();
    expect(loggedOut, isTrue);

    // 104 fail-closed without server confirmation: stays in 104, never fabricates HS-142.
    await tester.pumpWidget(_wrapWithSize(
      Builder(
        builder: (BuildContext ctx) => FilledButton(
          key: const Key('open-104-no-server'),
          onPressed: () => showDeleteAccount104Sheet(
            ctx,
            onProceed: (_) => deletedProceeded = true,
          ),
          child: const Text('open'),
        ),
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));
    await tester.tap(find.byKey(const Key('open-104-no-server')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-104-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(deletedProceeded, isFalse);
    expect(find.byKey(const Key('delete-104-server-required-error')),
        findsOneWidget);
    expect(find.textContaining('HS-142'), findsNothing);

    // Dismiss dialog, then verify unconfirmed responder (serverConfirmed: false) also refuses 105.
    await tester.tap(find.byKey(const Key('delete-104-cancel')));
    await tester.pumpAndSettle();

    DeleteRequestReceipt105? confirmedReceipt;
    await tester.pumpWidget(_wrapWithSize(
      Builder(
        builder: (BuildContext ctx) => Column(
          children: <Widget>[
            FilledButton(
              key: const Key('open-104-rejected'),
              onPressed: () => showDeleteAccount104Sheet(
                ctx,
                onSubmitDeleteRequest: () async =>
                    const DeleteRequestReceipt105(
                  serverConfirmed: false,
                  requestCode: 'HS-142',
                  serverMessage: 'Sunucu silme onayını doğrulamadı.',
                ),
                onProceed: (DeleteRequestReceipt105 r) {
                  deletedProceeded = true;
                  confirmedReceipt = r;
                },
              ),
              child: const Text('reject'),
            ),
            FilledButton(
              key: const Key('open-104-confirmed'),
              onPressed: () => showDeleteAccount104Sheet(
                ctx,
                onSubmitDeleteRequest: () async =>
                    const DeleteRequestReceipt105(
                  serverConfirmed: true,
                  requestCode: 'SRV-9042',
                ),
                onProceed: (DeleteRequestReceipt105 r) {
                  deletedProceeded = true;
                  confirmedReceipt = r;
                },
              ),
              child: const Text('confirm'),
            ),
          ],
        ),
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));

    await tester.tap(find.byKey(const Key('open-104-rejected')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(deletedProceeded, isFalse);
    expect(find.byKey(const Key('delete-104-server-required-error')),
        findsOneWidget);
    expect(find.textContaining('HS-142'), findsNothing);
    await tester.tap(find.byKey(const Key('delete-104-cancel')));
    await tester.pumpAndSettle();

    // Only explicit server-confirmed responder proceeds with its returned code.
    await tester.tap(find.byKey(const Key('open-104-confirmed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(deletedProceeded, isTrue);
    expect(confirmedReceipt?.requestCode, 'SRV-9042');
    expect(hasServerConfirmedDeleteTicket105(confirmedReceipt), isTrue);
    expect(
      hasServerConfirmedDeleteTicket105(const DeleteRequestReceipt105(
          serverConfirmed: false, requestCode: 'HS-142')),
      isFalse,
    );

    // 105 without server confirmation shows fail-closed guard and NEVER renders HS-142.
    await tester.pumpWidget(_wrapWithSize(
      const DeleteRequestReceived105Screen(),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
      size: const Size(360, 640),
      textScale: 1.3,
    ));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('delete-105-unconfirmed-guard')), findsOneWidget);
    expect(find.byKey(const Key('delete-105-confirmed-badge')), findsNothing);
    expect(find.textContaining('HS-142'), findsNothing);

    // 105 with explicit server-confirmed receipt renders that code + scope disclosure.
    await tester.pumpWidget(_wrapWithSize(
      const DeleteRequestReceived105Screen(
        requestCode: 'SRV-9042',
        serverConfirmed: true,
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
      size: const Size(360, 640),
      textScale: 1.3,
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-105-confirmed-badge')), findsOneWidget);
    expect(find.byKey(const Key('delete-105-summary')), findsOneWidget);
    expect(find.textContaining('SRV-9042'), findsOneWidget);
    expect(find.textContaining('HS-142'), findsNothing);
    // Tapping "Saklama kapsamı" exposes non-instant deletion & preview-only clarification.
    await tester.tap(find.byKey(const Key('delete-105-scope')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('bütün verilerin o anda silindiği anlamına gelmez'),
      findsOneWidget,
    );
    expect(find.textContaining('önizlemede gerçek'), findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '104 modal backdrop renders Profil background, compact target sizes >=44px, and handles 360x640 textScale 1.3',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();

    await tester.pumpWidget(_wrapWithSize(
      const SettingsModalBackdropPreviewScreen(
        kind: SettingsModalKind101To104.deleteAccount,
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
      localSampleMedia: true,
      size: const Size(360, 640),
      textScale: 1.3,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-modal-backdrop-scaffold')),
        findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.byKey(const Key('delete-104-dialog')), findsOneWidget);
    final Size proceedSize =
        tester.getSize(find.byKey(const Key('delete-104-proceed')));
    final Size termsSize =
        tester.getSize(find.byKey(const Key('delete-104-terms')));
    expect(proceedSize.height, greaterThanOrEqualTo(44));
    expect(termsSize.height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '099 and 100 synthetic state persists changes across re-open and supports loading/error/retry',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    final ProviderContainer container = ProviderContainer(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        authControllerProvider.overrideWith(() => auth),
        socialRepositoryProvider.overrideWithValue(social),
        accountRepositoryProvider.overrideWithValue(account),
        localSampleMediaProvider.overrideWithValue(true),
      ].cast(),
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const NotificationPrefsPreview099Screen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Toggle campaigns -> save -> unmount -> remount; state remains false=true!
    await tester.tap(find.byKey(const Key('notif-099-campaigns')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notif-099-save')));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const NotificationPrefsPreview099Screen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Switch campaigns =
        tester.widget(find.byKey(const Key('notif-099-campaigns')));
    expect(campaigns.value, isTrue);

    // Loading & error/retry states on 099
    final SyntheticSettingsPreviewController ctrl =
        container.read(syntheticSettingsPreviewProvider.notifier);
    ctrl.simulatePrefsState(loading: true);
    await tester.pump();
    expect(find.byKey(const Key('notif-099-loading')), findsOneWidget);

    ctrl.simulatePrefsState(loading: false, error: 'Sentetik bildirim hatası');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notif-099-error-banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('notif-099-retry-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notif-099-error-banner')), findsNothing);

    // 100 unblock persistence across re-open + loading/error/retry
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const BlockedUsersPreview100Screen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('blocked-100-user-101')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('blocked-100-confirm-btn-101')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-empty')), findsOneWidget);

    // Re-open 100: unblocked state stays empty.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const BlockedUsersPreview100Screen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-empty')), findsOneWidget);

    ctrl.simulateBlockedState(loading: true);
    await tester.pump();
    expect(find.byKey(const Key('blocked-100-loading')), findsOneWidget);

    ctrl.simulateBlockedState(loading: false, error: 'Sentetik liste hatası');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-error-banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('blocked-100-retry-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-error-banner')), findsNothing);

    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '101 switch error/retry + counter and 104 escrow 409 blocker stays synthetic',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    final ProviderContainer container = ProviderContainer(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        authControllerProvider.overrideWith(() => auth),
        socialRepositoryProvider.overrideWithValue(social),
        accountRepositoryProvider.overrideWithValue(account),
        localSampleMediaProvider.overrideWithValue(true),
      ].cast(),
    );
    addTearDown(container.dispose);

    // 101 switch error & retry + clearedPrivateStateCount increment
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildUstanomiTheme(),
          home: const SettingsModalBackdropPreviewScreen(
            kind: SettingsModalKind101To104.accountSwitch,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final SyntheticSettingsPreviewController ctrl =
        container.read(syntheticSettingsPreviewProvider.notifier);
    ctrl.simulateSwitchError('Sentetik hesap değiştirme hatası');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-101-error-banner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-101-retry-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-101-error-banner')), findsNothing);

    await tester.tap(find.byKey(const Key('account-101-row-101')));
    await tester.pumpAndSettle();
    expect(
      container.read(syntheticSettingsPreviewProvider).clearedPrivateStateCount,
      1,
    );

    // 104 simulated 409 blocker prevents proceeding until cleared
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          key: const ValueKey<String>('app-104'),
          theme: buildUstanomiTheme(),
          home: const SettingsModalBackdropPreviewScreen(
            key: ValueKey<String>('backdrop-104'),
            kind: SettingsModalKind101To104.deleteAccount,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    ctrl.simulateDeleteBlocked409(true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-104-blocker-error')), findsOneWidget);
    expect(
      container.read(syntheticSettingsPreviewProvider).lastDeleteTicketCode,
      isNull,
    );

    await tester.tap(find.byKey(const Key('delete-104-clear-blocker')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-104-blocker-error')), findsNothing);

    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    // Backdrop preview has no server responder: must remain fail-closed without HS-142.
    expect(find.byKey(const Key('delete-104-server-required-error')),
        findsOneWidget);
    expect(
      container.read(syntheticSettingsPreviewProvider).lastDeleteTicketCode,
      isNull,
    );
    expect(find.textContaining('HS-142'), findsNothing);
    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '098, 099, 100, 105 survive 360x640 textScale 2.0 without overflow and expose header semantics',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();

    for (final Widget screen in const <Widget>[
      SettingsPreview098Screen(),
      NotificationPrefsPreview099Screen(),
      BlockedUsersPreview100Screen(),
      DeleteRequestReceived105Screen(),
      DeleteRequestReceived105Screen(
        requestCode: 'SRV-9042',
        serverConfirmed: true,
      ),
    ]) {
      await tester.pumpWidget(_wrapWithSize(
        screen,
        authController: auth,
        socialRepo: social,
        accountRepo: account,
        localSampleMedia: true,
        size: const Size(360, 640),
        textScale: 2.0,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate(
            (Widget w) => w is Semantics && w.properties.header == true),
        findsWidgets,
      );
    }

    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '089, 090 -> 098 and 087 -> 099 GoRouter routes navigate without live API calls',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();

    final GoRouter router = GoRouter(
      initialLocation: kProfilePreviewCustomerPath,
      routes: <RouteBase>[
        GoRoute(
          path: kProfilePreviewCustomerPath,
          builder: (_, __) => const CustomerProfilePreview089Screen(),
        ),
        GoRoute(
          path: kProfilePreviewProPath,
          builder: (_, __) => const ProProfilePreview090Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewPath,
          builder: (_, __) => const SettingsPreview098Screen(),
        ),
        GoRoute(
          path: '/notifications/preview',
          builder: (_, __) => const NotificationsPreview087Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewNotificationsPath,
          builder: (_, __) => const NotificationPrefsPreview099Screen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Object>[
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          authControllerProvider.overrideWith(() => auth),
          socialRepositoryProvider.overrideWithValue(social),
          accountRepositoryProvider.overrideWithValue(account),
          localSampleMediaProvider.overrideWithValue(true),
        ].cast(),
        child: MaterialApp.router(
          theme: buildUstanomiTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 089 -> 098
    await tester.tap(find.byKey(const Key('profile-089-settings-icon')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('settings-098-account-switch')), findsOneWidget);

    // 090 -> 098 (requires Pro user per route/role guard)
    auth.setAuth(const AuthState(step: OtpStep.verified, user: _kProUser));
    await tester.pumpAndSettle();
    router.go(kProfilePreviewProPath);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-090-settings-icon')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('settings-098-account-switch')), findsOneWidget);

    // 087 -> 099
    router.go('/notifications/preview');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notif-087-prefs-cta')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notif-099-save')), findsOneWidget);

    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  testWidgets(
      '103 logout ends local session and activates login guard; 104 sub-routes and 105 return paths respect session state',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    final ProviderContainer container = ProviderContainer(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        authControllerProvider.overrideWith(() => auth),
        socialRepositoryProvider.overrideWithValue(social),
        accountRepositoryProvider.overrideWithValue(account),
        localSampleMediaProvider.overrideWithValue(true),
      ].cast(),
    );
    addTearDown(container.dispose);

    final GoRouter router = GoRouter(
      initialLocation: kSettingsPreviewPath,
      redirect: (_, GoRouterState st) =>
          appRedirect(container.read(authControllerProvider), st.uri),
      routes: <RouteBase>[
        GoRoute(
          path: kSettingsPreviewPath,
          builder: (_, __) => const SettingsPreview098Screen(),
        ),
        GoRoute(
          path: kProfilePreviewGuestPath,
          builder: (_, __) => const GuestProfilePreview088Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewDeleteReceivedPath,
          builder: (_, GoRouterState state) {
            final DeleteRequestReceipt105? receipt =
                state.extra is DeleteRequestReceipt105
                    ? state.extra! as DeleteRequestReceipt105
                    : null;
            return DeleteRequestReceived105Screen(
              requestCode: receipt?.requestCode,
              serverConfirmed: receipt?.serverConfirmed ?? false,
            );
          },
        ),
        GoRoute(
          path: '/legal/:slug',
          builder: (_, GoRouterState s) => Scaffold(
            body: Center(child: Text('LEGAL_${s.pathParameters['slug']}')),
          ),
        ),
        GoRoute(
          path: '/jobs',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('JOBS_PAGE'))),
        ),
        GoRoute(
          path: '/login',
          builder: (_, __) =>
              const Scaffold(body: Center(child: Text('LOGIN_PAGE'))),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: buildUstanomiTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 104 sub-routes (/legal/kvkk and /jobs) + cancel preserves 098 session
    await tester.tap(find.byKey(const Key('settings-098-delete-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-terms')));
    await tester.pumpAndSettle();
    expect(find.text('LEGAL_kvkk'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-open-jobs')));
    await tester.pumpAndSettle();
    expect(find.text('JOBS_PAGE'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-cancel')));
    await tester.pumpAndSettle();
    expect(container.read(authControllerProvider).isLoggedIn, isTrue);

    // 103 cancel preserves session; 103 confirm ends client session & enforces login guard
    await tester.tap(find.byKey(const Key('settings-098-logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout-103-cancel')));
    await tester.pumpAndSettle();
    expect(container.read(authControllerProvider).isLoggedIn, isTrue);

    await tester.tap(find.byKey(const Key('settings-098-logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout-103-confirm')));
    await tester.pumpAndSettle();
    expect(container.read(authControllerProvider).isLoggedIn, isFalse);
    expect(find.text('Misafir profili'), findsOneWidget);

    router.go(kSettingsPreviewPath);
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PAGE'), findsOneWidget);

    // Re-auth, visit unconfirmed 105 (support note + back-to-login leaves session intact)
    auth.setAuth(const AuthState(step: OtpStep.verified, user: _kCustomerUser));
    await tester.pumpAndSettle();
    router.go(kSettingsPreviewDeleteReceivedPath);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('delete-105-unconfirmed-guard')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-105-support')));
    await tester.pumpAndSettle();
    expect(find.textContaining('destek ekibi'), findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-105-login')));
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PAGE'), findsOneWidget);
    expect(container.read(authControllerProvider).isLoggedIn, isTrue);

    // Verified 105 back-to-login clears local session cleanly
    router.go(
      kSettingsPreviewDeleteReceivedPath,
      extra: const DeleteRequestReceipt105(
        serverConfirmed: true,
        requestCode: 'SRV-9042',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-105-confirmed-badge')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-105-login')));
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PAGE'), findsOneWidget);
    expect(container.read(authControllerProvider).isLoggedIn, isFalse);

    expect(social.calls, isEmpty);
    expect(account.calls, isEmpty);
  });

  test(
      'HTTP adapter contract: ApiAccountRepository 409/500/200-without-ticket and ApiAuthRepository logout',
      () async {
    final List<String> paths = <String>[];
    int mode = 409;
    final _HttpMockAdapter adapter = _HttpMockAdapter((RequestOptions opt) {
      paths.add(opt.path);
      if (opt.path.contains('delete_account')) {
        if (mode == 409) {
          return _httpJson(<String, Object?>{
            'status': 'error',
            'errorCode': 'ACTIVE_ESCROW_BLOCKS_DELETION',
            'message': 'Bekleyen ödemeniz var.',
          }, status: 409);
        }
        if (mode == 500) {
          return _httpJson(<String, Object?>{
            'status': 'error',
            'errorCode': 'SERVER_ERROR',
            'message': 'Sunucu geçici olarak yanıt veremiyor.',
          }, status: 500);
        }
        return _httpJson(<String, Object?>{
          'status': 'ok',
          'message': 'Hesabınız kalıcı olarak silindi.',
        }, status: 200);
      }
      if (opt.path.contains('me.php')) {
        if (mode == 503) {
          return _httpJson(<String, Object?>{
            'status': 'error',
            'message': 'Sunucu erişilemiyor.',
          }, status: 503);
        }
        return _httpJson(<String, Object?>{'status': 'ok'}, status: 200);
      }
      return _httpJson(<String, Object?>{'csrf_token': 'tok-1'}, status: 200);
    });
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.ustanomi.test'))
      ..httpClientAdapter = adapter;
    final MemorySessionStore store = MemorySessionStore();
    final ApiClient api = ApiClient(dio, store: store);
    await api.useSession(
      const <String, String>{'PHPSESSID': 'sess-a'},
      'csrf-a',
      refreshToken: 'ref-a',
    );
    final ApiAccountRepository realAccount = ApiAccountRepository(api);
    final ApiAuthRepository realAuth = ApiAuthRepository(api);

    // 409 preserves session and raises ACTIVE_ESCROW_BLOCKS_DELETION
    mode = 409;
    await expectLater(
      realAccount.deleteAccount(),
      throwsA(isA<ApiException>()
          .having((ApiException e) => e.statusCode, 'status', 409)
          .having((ApiException e) => e.errorCode, 'code',
              'ACTIVE_ESCROW_BLOCKS_DELETION')),
    );
    expect(api.hasSession, isTrue);

    // 500 preserves session
    mode = 500;
    await expectLater(
      realAccount.deleteAccount(),
      throwsA(isA<ApiException>()
          .having((ApiException e) => e.statusCode, 'status', 500)),
    );
    expect(api.hasSession, isTrue);

    // 200 resets session and has no HS-* ticket code
    mode = 200;
    final String okMsg = await realAccount.deleteAccount();
    expect(okMsg, 'Hesabınız kalıcı olarak silindi.');
    expect(okMsg.contains('HS-'), isFalse);
    expect(api.hasSession, isFalse);

    // ApiAuthRepository logout clears local session even on 503 server failure
    await api.useSession(
      const <String, String>{'PHPSESSID': 'sess-b'},
      'csrf-b',
      refreshToken: 'ref-b',
    );
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final ProviderContainer container = ProviderContainer(
      overrides: <Object>[
        apiClientProvider.overrideWithValue(api),
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(realAuth),
        authControllerProvider.overrideWith(() => auth),
      ].cast(),
    );
    addTearDown(container.dispose);

    mode = 503;
    await container.read(authControllerProvider.notifier).logout();
    expect(container.read(authControllerProvider).isLoggedIn, isFalse);
    expect(api.hasSession, isFalse);
    expect(paths.any((String p) => p.contains('delete_account')), isTrue);
    expect(paths.any((String p) => p.contains('me.php')), isTrue);
  });

  testWidgets(
      '104 widget keeps dialog open on 409/500 and sync 200-without-ticket and never shows HS-142',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    int scenario = 409;
    bool proceeded105 = false;

    await tester.pumpWidget(_wrapWithSize(
      Builder(
        builder: (BuildContext ctx) => FilledButton(
          key: const Key('open-http-104'),
          onPressed: () => showDeleteAccount104Sheet(
            ctx,
            onSubmitDeleteRequest: () async {
              if (scenario == 409) {
                return const DeleteRequestReceipt105(
                  serverConfirmed: false,
                  serverMessage: 'Bekleyen ödemeniz var.',
                );
              }
              if (scenario == 500) {
                return const DeleteRequestReceipt105(
                  serverConfirmed: false,
                  serverMessage: 'Sunucu geçici olarak yanıt veremiyor.',
                );
              }
              return const DeleteRequestReceipt105(
                serverConfirmed: false,
                serverMessage: 'Hesabınız kalıcı olarak silindi.',
              );
            },
            onProceed: (_) => proceeded105 = true,
          ),
          child: const Text('open'),
        ),
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));

    await tester.tap(find.byKey(const Key('open-http-104')));
    await tester.pumpAndSettle();

    scenario = 409;
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-104-server-required-error')),
        findsOneWidget);
    expect(find.textContaining('Bekleyen ödemeniz var.'), findsOneWidget);
    expect(find.textContaining('HS-142'), findsNothing);
    expect(proceeded105, isFalse);

    scenario = 500;
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sunucu geçici olarak yanıt veremiyor.'),
        findsOneWidget);
    expect(proceeded105, isFalse);

    scenario = 200;
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hesabınız kalıcı olarak silindi.'),
        findsOneWidget);
    expect(find.textContaining('HS-142'), findsNothing);
    expect(proceeded105, isFalse);
  });

  test(
      'parseDeleteRequestReceipt105 fails closed on HTML, error status, blank code and sync 200',
      () {
    expect(
      parseDeleteRequestReceipt105('<html><body>403 Forbidden</body></html>')
          .serverConfirmed,
      isFalse,
    );
    expect(
      parseDeleteRequestReceipt105(<String, Object?>{
        'status': 'error',
        'requestCode': 'HS-999',
        'message': 'Yetkisiz işlem.',
      }).serverConfirmed,
      isFalse,
    );
    expect(
      parseDeleteRequestReceipt105(<String, Object?>{
        'status': 'ok',
        'requestCode': '   ',
      }).serverConfirmed,
      isFalse,
    );
    final DeleteRequestReceipt105 sync200 =
        parseDeleteRequestReceipt105(<String, Object?>{
      'status': 'ok',
      'message': 'Hesabınız ve kimlik verileriniz silindi.',
    });
    expect(sync200.serverConfirmed, isFalse);
    expect(hasServerConfirmedDeleteTicket105(sync200), isFalse);

    final DeleteRequestReceipt105 confirmed =
        parseDeleteRequestReceipt105(<String, Object?>{
      'status': 'ok',
      'requestCode': 'REQ-7012',
    });
    expect(hasServerConfirmedDeleteTicket105(confirmed), isTrue);
    expect(confirmed.requestCode, 'REQ-7012');
  });

  test(
      'HTTP adapter negative contract: 403/429/503-HTML preserve session in ApiAccountRepository',
      () async {
    int mode = 403;
    final _HttpMockAdapter adapter = _HttpMockAdapter((RequestOptions opt) {
      if (opt.path.contains('delete_account')) {
        if (mode == 403) {
          return _httpJson(<String, Object?>{
            'status': 'error',
            'errorCode': 'CSRF_VALIDATION_FAILED',
            'message': 'Güvenlik doğrulaması başarısız.',
          }, status: 403);
        }
        if (mode == 429) {
          return _httpJson(<String, Object?>{
            'status': 'error',
            'errorCode': 'RATE_LIMITED',
            'message': 'Çok fazla deneme yapıldı.',
          }, status: 429);
        }
        return ResponseBody.fromString(
          '<html><body>503 Service Unavailable</body></html>',
          503,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['text/html'],
          },
        );
      }
      return _httpJson(<String, Object?>{'csrf_token': 'tok-neg'}, status: 200);
    });
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.ustanomi.test'))
      ..httpClientAdapter = adapter;
    final ApiClient api = ApiClient(dio, store: MemorySessionStore());
    await api.useSession(
      const <String, String>{'PHPSESSID': 'sess-neg'},
      'csrf-neg',
      refreshToken: 'ref-neg',
    );
    final ApiAccountRepository repo = ApiAccountRepository(api);

    for (final int m in <int>[403, 429, 503]) {
      mode = m;
      await expectLater(
        repo.deleteAccount(),
        throwsA(isA<ApiException>()
            .having((ApiException e) => e.statusCode, 'status', m)),
      );
      expect(api.hasSession, isTrue);
    }
  });

  testWidgets(
      '104 and 103 resist double-tap and recover cleanly after thrown ApiException',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    int submitCalls = 0;
    Completer<DeleteRequestReceipt105?>? pending;
    bool throwNext = false;
    int logoutCalls = 0;

    await tester.pumpWidget(_wrapWithSize(
      Builder(
        builder: (BuildContext ctx) => Column(
          children: <Widget>[
            FilledButton(
              key: const Key('open-resilient-104'),
              onPressed: () => showDeleteAccount104Sheet(
                ctx,
                onSubmitDeleteRequest: () {
                  submitCalls++;
                  if (throwNext) {
                    throw ApiException('Bağlantı zaman aşımı.',
                        statusCode: 503);
                  }
                  pending = Completer<DeleteRequestReceipt105?>();
                  return pending!.future;
                },
              ),
              child: const Text('104'),
            ),
            FilledButton(
              key: const Key('open-resilient-103'),
              onPressed: () => showLogoutConfirm103Dialog(
                ctx,
                onConfirmed: () => logoutCalls++,
              ),
              child: const Text('103'),
            ),
          ],
        ),
      ),
      authController: auth,
      socialRepo: social,
      accountRepo: account,
    ));

    // Double-tap while in-flight invokes onSubmitDeleteRequest once
    await tester.tap(find.byKey(const Key('open-resilient-104')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pump();
    expect(submitCalls, 1);

    pending!.complete(const DeleteRequestReceipt105(
      serverConfirmed: false,
      serverMessage: 'Geçici ağ hatası.',
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-104-server-required-error')),
        findsOneWidget);

    // Thrown ApiException resets busy state and shows error without locking CTA
    throwNext = true;
    await tester.tap(find.byKey(const Key('delete-104-proceed')));
    await tester.pumpAndSettle();
    expect(submitCalls, 2);
    expect(find.textContaining('Bağlantı zaman aşımı.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete-104-cancel')));
    await tester.pumpAndSettle();

    // 103 rapid confirm calls onConfirmed once
    await tester.tap(find.byKey(const Key('open-resilient-103')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout-103-confirm')));
    await tester.pump();
    expect(logoutCalls, 1);
    await tester.pumpAndSettle();
  });

  testWidgets(
      '099/100/105 show back arrow instead of home on direct route and suspend blocks 098/105',
      (WidgetTester tester) async {
    final _FixedAuthController auth = _FixedAuthController(_kCustomerUser);
    final _RecordingSocialRepository social = _RecordingSocialRepository();
    final _RecordingAccountRepository account = _RecordingAccountRepository();
    final ProviderContainer container = ProviderContainer(
      overrides: <Object>[
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        localSampleMediaProvider.overrideWithValue(true),
        authControllerProvider.overrideWith(() => auth),
        socialRepositoryProvider.overrideWithValue(social),
        accountRepositoryProvider.overrideWithValue(account),
      ].cast(),
    );
    addTearDown(container.dispose);

    final GoRouter router = GoRouter(
      initialLocation: kSettingsPreviewNotificationsPath,
      redirect: (_, GoRouterState st) =>
          appRedirect(container.read(authControllerProvider), st.uri),
      routes: <RouteBase>[
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('LOGIN_PAGE')),
        ),
        GoRoute(
          path: kSuspendedPath,
          builder: (_, __) => const Scaffold(body: Text('SUSPENDED_PAGE')),
        ),
        GoRoute(
          path: kSettingsPreviewPath,
          builder: (_, __) => const SettingsPreview098Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewNotificationsPath,
          builder: (_, __) => const NotificationPrefsPreview099Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewBlockedPath,
          builder: (_, __) => const BlockedUsersPreview100Screen(),
        ),
        GoRoute(
          path: kSettingsPreviewDeleteReceivedPath,
          builder: (_, __) => const DeleteRequestReceived105Screen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: buildUstanomiTheme(brightness: Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 099 direct visit shows back arrow (no stray home icon) and returns to 098
    expect(find.byKey(const Key('notif-099-back-arrow')), findsOneWidget);
    expect(find.byIcon(Icons.home), findsNothing);
    await tester.tap(find.byKey(const Key('notif-099-back-arrow')));
    await tester.pumpAndSettle();
    expect(find.text('Hesap ve gizlilik'), findsOneWidget);

    // 100 direct visit shows back arrow and returns to 098
    router.go(kSettingsPreviewBlockedPath);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('blocked-100-back-arrow')), findsOneWidget);
    expect(find.byIcon(Icons.home), findsNothing);
    await tester.tap(find.byKey(const Key('blocked-100-back-arrow')));
    await tester.pumpAndSettle();
    expect(find.text('Hesap ve gizlilik'), findsOneWidget);

    // 105 direct visit shows back arrow (not home) and returns to 098 while logged in
    router.go(kSettingsPreviewDeleteReceivedPath);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-105-back-arrow')), findsOneWidget);
    expect(find.byIcon(Icons.home), findsNothing);
    await tester.tap(find.byKey(const Key('delete-105-back-arrow')));
    await tester.pumpAndSettle();
    expect(find.text('Hesap ve gizlilik'), findsOneWidget);

    // Suspended account is blocked from 105 too
    auth.setAuth(const AuthState(suspendedReason: 'Hesap askıda.'));
    router.go(kSettingsPreviewDeleteReceivedPath);
    await tester.pumpAndSettle();
    expect(find.text('SUSPENDED_PAGE'), findsOneWidget);
  });
}

typedef _HttpHandler = ResponseBody Function(RequestOptions options);

class _HttpMockAdapter implements HttpClientAdapter {
  _HttpMockAdapter(this._handler);
  final _HttpHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _httpJson(Map<String, Object?> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
