import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart'
    show localSampleMediaProvider;
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/receipt.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_preview_screens.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/requests/offer_models.dart';
import 'package:ustanomi_flutter/features/settings/notification_prefs.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(this._user);
  final AuthUser? _user;

  @override
  AuthState build() => _user == null
      ? const AuthState()
      : AuthState(step: OtpStep.verified, user: _user);

  void setAuth(AuthState next) => state = next;
}

class _RecordingMessagesRepository implements MessagesRepository {
  final List<String> calls = <String>[];

  @override
  Future<({List<ChatThread> threads, int totalUnread})> inbox() async {
    calls.add('inbox');
    return (threads: const <ChatThread>[], totalUnread: 0);
  }

  @override
  Future<ThreadPage> thread(String threadCode,
      {int afterId = 0, int beforeId = 0}) async {
    calls.add('thread:$threadCode');
    throw UnimplementedError();
  }

  @override
  Future<SendResult> send(int recipientUserId, String body,
      {int? replyToId, String? mediaToken}) async {
    calls.add('send:$recipientUserId:$body');
    throw UnimplementedError();
  }

  @override
  Future<void> markRead(String threadCode, int lastMessageId) async {
    calls.add('markRead:$threadCode');
  }

  @override
  Future<List<ChatReaction>> react(int messageId, String? emoji) async {
    calls.add('react:$messageId');
    return const <ChatReaction>[];
  }

  @override
  Future<String> uploadPhoto(String path) async {
    calls.add('uploadPhoto:$path');
    throw UnimplementedError();
  }

  @override
  Future<void> decideRequest(String threadCode, {required bool accept}) async {
    calls.add('decideRequest:$threadCode:$accept');
  }

  @override
  Future<void> setMuted(String threadCode, {required bool muted}) async {
    calls.add('setMuted:$threadCode:$muted');
  }
}

class _RecordingNotificationsRepository implements NotificationsRepository {
  final List<String> calls = <String>[];

  @override
  Future<({List<AppNotification> items, int unread})> list() async {
    calls.add('list');
    return (items: const <AppNotification>[], unread: 0);
  }

  @override
  Future<void> markRead(int id) async {
    calls.add('markRead:$id');
  }

  @override
  Future<void> markAllRead() async {
    calls.add('markAllRead');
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

const AuthUser _customer =
    AuthUser(id: 1, displayName: 'Elif Kaya', role: 'CUSTOMER');
const AuthUser _otherUser =
    AuthUser(id: 99, displayName: 'Üçüncü Şahıs', role: 'CUSTOMER');

MessagingPreviewArgs _args() => const MessagingPreviewArgs(
      job: EscrowJob(
        id: 2048,
        requestCode: 'US-2048',
        customerId: 1,
        masterId: 2,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Dolap montajı',
        description: 'Üç kapağın montajı.',
        amountKurus: 250000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
        paymentReference: 'US-2048',
        proName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
        customerName: 'Elif Kaya',
      ),
      offer: Offer(
        offerId: 501,
        leadId: 2,
        proUserId: 2,
        subMerchantId: 'demo_sm_emre',
        proDisplayName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
        category: 'Mobilya Montaj',
        priceKurus: 250000,
        estimatedDuration: 'Yarın · 10.00 – 12.00',
        warrantyLabel: '30 gün işçilik',
        proposalNote: 'Dolap montajı ve kapak ayarı.',
        state: 'PENDING',
        leadTitle: 'Dolap montajı',
        proVerified: true,
      ),
    );

Widget _wrap(
  Widget child, {
  AuthUser? user = _customer,
  required _RecordingMessagesRepository msgRepo,
  required _RecordingNotificationsRepository notifRepo,
  required _RecordingJobsRepository jobsRepo,
  _FixedAuthController? authController,
  bool localSample = false,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: <dynamic>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      authControllerProvider
          .overrideWith(() => authController ?? _FixedAuthController(user)),
      messagesRepositoryProvider.overrideWithValue(msgRepo),
      notificationsRepositoryProvider.overrideWithValue(notifRepo),
      jobsRepositoryProvider.overrideWithValue(jobsRepo),
      notificationPrefsRepositoryProvider
          .overrideWithValue(DemoNotificationPrefsRepository()),
      smsFallbackRepositoryProvider
          .overrideWithValue(DemoSmsFallbackRepository()),
      localSampleMediaProvider.overrideWithValue(localSample),
    ].cast(),
    child: MaterialApp(
      key: UniqueKey(),
      theme: buildUstanomiTheme(),
      home: child,
    ),
  );
}

void main() {
  test(
      '086 attachment and 087 notification access guards enforce strict ownership',
      () {
    final MessagingPreviewArgs a = _args();

    // 086: participant pairs only & matching job id
    expect(
      canShareAttachment086(a.job, viewerUserId: 1, counterpartyUserId: 2),
      isTrue,
    );
    expect(
      canShareAttachment086(a.job, viewerUserId: 2, counterpartyUserId: 1),
      isTrue,
    );
    expect(
      canShareAttachment086(a.job, viewerUserId: 99, counterpartyUserId: 2),
      isFalse,
    );
    expect(
      canShareAttachment086(a.job, viewerUserId: 1, counterpartyUserId: 99),
      isFalse,
    );
    expect(
      canShareAttachment086(a.job, viewerUserId: 1, counterpartyUserId: 1),
      isFalse,
    );
    expect(
      canShareAttachment086(a.job,
          viewerUserId: 1, counterpartyUserId: 2, attachmentJobId: 9999),
      isFalse,
    );

    // 087: owner + safe internal route
    final SyntheticNotificationItem validNotif = a.notifications.first;
    expect(canOpenNotification087(validNotif, viewerUserId: 1), isTrue);
    expect(canOpenNotification087(validNotif, viewerUserId: null), isFalse);
    expect(canOpenNotification087(validNotif, viewerUserId: 99), isFalse);

    const SyntheticNotificationItem externalNotif = SyntheticNotificationItem(
      id: 'bad1',
      icon: Icons.warning_amber_rounded,
      title: 'Dış bağlantı',
      subtitle: 'x',
      targetRoute: 'https://evil.example',
      ownerUserId: 1,
    );
    expect(canOpenNotification087(externalNotif, viewerUserId: 1), isFalse);

    const SyntheticNotificationItem traversalNotif = SyntheticNotificationItem(
      id: 'bad2',
      icon: Icons.warning_amber_rounded,
      title: 'Üst dizin',
      subtitle: 'x',
      targetRoute: '/../secret',
      ownerUserId: 1,
    );
    expect(canOpenNotification087(traversalNotif, viewerUserId: 1), isFalse);
  });

  testWidgets('081->068 opens İşlerim preview cleanly with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        InboxPreview081Screen(args: _args()),
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gelen kutusu'), findsOneWidget);
    expect(find.text('Emre Yılmaz'), findsOneWidget);
    expect(find.text('Ayşe Demir'), findsOneWidget);
    expect(find.text('İşlerimi aç'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inbox-081-open-jobs-cta')));
    await tester.pumpAndSettle();

    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(msgRepo.calls, isEmpty);
    expect(notifRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      '082 accept->083->051 preserves selected pro/offer/amount even when chat writes another price, ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        MessageRequestsPreview082Screen(args: _args()),
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mesaj istekleri'), findsOneWidget);
    expect(find.text('Kabul etmeden okundu bilgisi gitmez.'), findsOneWidget);
    expect(msgRepo.calls, isEmpty);

    await tester.tap(find.byKey(const Key('requests-082-accept-cta')));
    await tester.pumpAndSettle();

    // Now on 083 ChatPreview083Screen
    expect(find.text('Dolap montajı · US-2048'), findsOneWidget);
    expect(find.text('Teklifi aç'), findsOneWidget);

    // Type a different price in chat -> must NOT alter locked Offer (2.500 TL)
    await tester.enterText(
      find.byKey(const Key('chat-083-input')),
      'Fiyat 1.200 TL olsun mu?',
    );
    await tester.tap(find.byKey(const Key('chat-083-send-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Fiyat 1.200 TL olsun mu?'), findsOneWidget);
    expect(msgRepo.calls, isEmpty);

    // Tap Teklifi aç -> 051 OfferDetailScreen preserves 2.500 TL (never 1.200 TL!)
    await tester.tap(find.byKey(const Key('chat-083-open-offer-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Teklif ayrıntısı'), findsOneWidget);
    expect(find.textContaining('Emre Yılmaz'), findsWidgets);
    expect(find.text('2.500 TL'), findsWidgets);
    expect(find.textContaining('1.200'), findsNothing);
    expect(msgRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      '084->083 return, 085 scope + Vazgeç cancel, 085 confirm delete->081, and 086 attachment access guard with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    await tester.pumpWidget(
      _wrap(
        ChatPreview083Screen(args: _args()),
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    // 083 -> 086 (party allowed -> Vazgeç -> 083)
    await tester.tap(find.byKey(const Key('chat-083-attach-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Ek gönder'), findsOneWidget);
    expect(find.text('Fotoğraf veya video'), findsOneWidget);
    expect(find.byKey(const Key('attach-086-guard-note')), findsNothing);
    await tester.tap(find.byKey(const Key('attach-086-cancel-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Ek gönder'), findsNothing);

    // 083 -> 084 -> Sohbete dön -> 083
    await tester.tap(find.byKey(const Key('chat-083-more-options')));
    await tester.pumpAndSettle();
    expect(find.text('Sohbet seçenekleri'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chat-084-back-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Sohbet seçenekleri'), findsNothing);

    // 083 -> 084 -> 085 scope clear -> Vazgeç keeps thread
    await tester.tap(find.byKey(const Key('chat-083-more-options')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-084-delete-row')));
    await tester.pumpAndSettle();

    expect(find.text('Sohbet silinsin mi?'), findsOneWidget);
    expect(
      find.text(
          'Konuşma gelen kutusundan kaldırılacak. İş kayıtları ayrıca saklanır.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('delete-085-cancel-row')));
    await tester.pumpAndSettle();
    expect(find.text('Sohbet silinsin mi?'), findsNothing);
    expect(find.text('Teklifi aç'), findsOneWidget);

    // 084 -> 085 -> confirm delete -> returns locally to 081 (Emre hidden, job intact)
    await tester.tap(find.byKey(const Key('chat-083-more-options')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-084-delete-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-085-confirm-cta')));
    await tester.pumpAndSettle();

    expect(find.text('Gelen kutusu'), findsOneWidget);
    expect(find.byKey(const Key('inbox-081-emre-row')), findsNothing);
    expect(find.byKey(const Key('inbox-081-open-jobs-cta')), findsOneWidget);
    expect(msgRepo.calls, isEmpty);

    // Third-party user is blocked from 083 chat AND blocked on 086 attachment picker
    await tester.pumpWidget(
      _wrap(
        ChatPreview083Screen(args: _args()),
        user: _otherUser,
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-083-access-guard')), findsOneWidget);
    expect(find.byKey(const Key('chat-083-attach-btn')), findsNothing);

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (BuildContext ctx) => Scaffold(
            body: FilledButton(
              key: const Key('direct-086-open'),
              onPressed: () => showChatAttachment086Sheet(
                ctx,
                _args(),
                viewerUserId: _otherUser.id,
              ),
              child: const Text('Aç'),
            ),
          ),
        ),
        user: _otherUser,
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('direct-086-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('attach-086-guard-note')), findsOneWidget);
    expect(msgRepo.calls, isEmpty);
  });

  testWidgets(
      '087 enforces notification access control and transitions 087->099 with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    SyntheticNotificationItem? openedItem;

    // Unauthorized user (id: 99) blocked from customer's notification (ownerUserId: 1)
    await tester.pumpWidget(
      _wrap(
        NotificationsPreview087Screen(
          args: _args(),
          onNotificationOpened: (SyntheticNotificationItem i) => openedItem = i,
        ),
        user: _otherUser,
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('notif-087-item-n1')));
    await tester.pumpAndSettle();
    expect(openedItem, isNull);
    expect(find.byKey(const Key('notif-087-access-denied')), findsOneWidget);

    // Owner (id: 1) allowed + 087 -> 099
    await tester.pumpWidget(
      _wrap(
        NotificationsPreview087Screen(
          args: _args(),
          onNotificationOpened: (SyntheticNotificationItem i) => openedItem = i,
        ),
        user: _customer,
        msgRepo: msgRepo,
        notifRepo: notifRepo,
        jobsRepo: jobsRepo,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('notif-087-item-n1')));
    await tester.pumpAndSettle();
    expect(openedItem?.id, 'n1');

    await tester.tap(find.byKey(const Key('notif-087-prefs-cta')));
    await tester.pumpAndSettle();
    expect(find.text('Bildirim tercihleri'), findsOneWidget);
    expect(msgRepo.calls, isEmpty);
    expect(notifRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'Demo isolation: bare 081-083 and 087 without localSample never leak demo records',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Widget w in const <Widget>[
      InboxPreview081Screen(),
      MessageRequestsPreview082Screen(),
      ChatPreview083Screen(),
      NotificationsPreview087Screen(),
    ]) {
      await tester.pumpWidget(
        _wrap(
          w,
          msgRepo: msgRepo,
          notifRepo: notifRepo,
          jobsRepo: jobsRepo,
          localSample: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Önizleme verisi bulunamadı.'), findsOneWidget);
      expect(find.textContaining('Emre Yılmaz'), findsNothing);
      expect(find.textContaining('US-2048'), findsNothing);
      expect(msgRepo.calls, isEmpty);
      expect(notifRepo.calls, isEmpty);
    }
  });

  testWidgets(
      'UST150 T7A: 084 & 086 sheet height ratios match 390x844 reference and stay overflow-free on 360x640',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(390, 844), Size(360, 640)]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          ChatPreview083Screen(args: _args()),
          user: _customer,
          msgRepo: msgRepo,
          notifRepo: notifRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();

      // 084 sheet ratio (~0.78 in ref) + return flow
      await tester.tap(find.byKey(const Key('chat-083-more-options')));
      await tester.pumpAndSettle();
      final Size sheet084 = tester.getSize(find.byType(BottomSheet));
      expect(sheet084.height / viewport.height, inInclusiveRange(0.74, 0.88));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('chat-084-back-cta')));
      await tester.pumpAndSettle();

      // 086 sheet ratio (~0.70 in ref) + access + cancel flow
      await tester.tap(find.byKey(const Key('chat-083-attach-btn')));
      await tester.pumpAndSettle();
      final Size sheet086 = tester.getSize(find.byType(BottomSheet));
      expect(sheet086.height / viewport.height, inInclusiveRange(0.66, 0.88));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('attach-086-cancel-cta')));
      await tester.pumpAndSettle();
    }

    expect(msgRepo.calls, isEmpty);
    expect(notifRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'UST150 P083: account switch A->B->A drops old bubbles & draft, amount mismatch blocks offer on 360x640 & 390x844 with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    for (final Size viewport in const <Size>[Size(360, 640), Size(390, 844)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FixedAuthController authCtrl = _FixedAuthController(_customer);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <dynamic>[
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
            authControllerProvider.overrideWith(() => authCtrl),
            messagesRepositoryProvider.overrideWithValue(msgRepo),
            notificationsRepositoryProvider.overrideWithValue(notifRepo),
            jobsRepositoryProvider.overrideWithValue(jobsRepo),
            notificationPrefsRepositoryProvider
                .overrideWithValue(DemoNotificationPrefsRepository()),
            smsFallbackRepositoryProvider
                .overrideWithValue(DemoSmsFallbackRepository()),
            localSampleMediaProvider.overrideWithValue(false),
          ].cast(),
          child: MaterialApp(
            theme: buildUstanomiTheme(),
            home: ChatPreview083Screen(args: _args()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Send local bubble + enter unsent draft under account A (_customer)
      await tester.enterText(
          find.byKey(const Key('chat-083-input')), 'A özel balon');
      await tester.tap(find.byKey(const Key('chat-083-send-btn')));
      await tester.pumpAndSettle();
      expect(find.text('A özel balon'), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key('chat-083-input')), 'A gizli taslak');
      await tester.pumpAndSettle();

      // Account switch A -> B (_otherUser) hides everything
      authCtrl
          .setAuth(const AuthState(step: OtpStep.verified, user: _otherUser));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-083-access-guard')), findsOneWidget);
      expect(find.text('A özel balon'), findsNothing);
      expect(find.byKey(const Key('chat-083-input')), findsNothing);

      // Account switch B -> A (_customer) resets cleanly with no carried-over bubble or draft
      authCtrl
          .setAuth(const AuthState(step: OtpStep.verified, user: _customer));
      await tester.pumpAndSettle();
      expect(find.text('A özel balon'), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('chat-083-input')))
            .controller!
            .text,
        isEmpty,
      );

      // Mismatched amount between job (250000) and offer (310000) blocks Teklifi aç
      final MessagingPreviewArgs base = _args();
      final MessagingPreviewArgs mismatch = base.copyWith(
        offer: Offer(
          offerId: base.offer.offerId,
          leadId: base.offer.leadId,
          proUserId: base.offer.proUserId,
          subMerchantId: base.offer.subMerchantId,
          proDisplayName: base.offer.proDisplayName,
          proHandle: base.offer.proHandle,
          category: base.offer.category,
          priceKurus: 310000,
          estimatedDuration: base.offer.estimatedDuration,
          warrantyLabel: base.offer.warrantyLabel,
          proposalNote: base.offer.proposalNote,
          state: base.offer.state,
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _wrap(
          ChatPreview083Screen(args: mismatch),
          user: _customer,
          msgRepo: msgRepo,
          notifRepo: notifRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
                find.byKey(const Key('chat-083-open-offer-cta')))
            .onPressed,
        isNull,
      );
    }

    expect(msgRepo.calls, isEmpty);
    expect(notifRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });

  testWidgets(
      'UST150 P083B: pins job-lead-offer from selection source, blocks 902/2, 501/8, 902/8 on copyWith & refresh, preserves new selection & 086 on 360x640 & 390x844 with ZERO repo calls',
      (WidgetTester tester) async {
    final _RecordingMessagesRepository msgRepo = _RecordingMessagesRepository();
    final _RecordingNotificationsRepository notifRepo =
        _RecordingNotificationsRepository();
    final _RecordingJobsRepository jobsRepo = _RecordingJobsRepository();

    Offer makeOffer({
      required int offerId,
      required int leadId,
      int priceKurus = 250000,
    }) =>
        Offer(
          offerId: offerId,
          leadId: leadId,
          proUserId: 2,
          subMerchantId: 'demo_sm_emre',
          proDisplayName: 'Emre Yılmaz',
          proHandle: 'emre.marangoz',
          category: 'Mobilya Montaj',
          priceKurus: priceKurus,
          estimatedDuration: 'Yarın · 10.00 – 12.00',
          warrantyLabel: '30 gün işçilik',
          proposalNote: 'Sentetik P083B teklif #$offerId',
          state: 'PENDING',
          leadTitle: 'Dolap montajı',
          proVerified: true,
        );

    for (final Size viewport in const <Size>[Size(360, 640), Size(390, 844)]) {
      final MessagingPreviewArgs base = _args();

      // 1 & 2) Direct args & copyWith for job 2048 (same pro=2, same amount=250000) must reject 902/2, 501/8, 902/8
      for (final (int oId, int lId) in const <(int, int)>[
        (902, 2),
        (501, 8),
        (902, 8),
      ]) {
        for (final MessagingPreviewArgs candidate in <MessagingPreviewArgs>[
          MessagingPreviewArgs(
            job: base.job,
            offer: makeOffer(offerId: oId, leadId: lId),
          ),
          base.copyWith(offer: makeOffer(offerId: oId, leadId: lId)),
        ]) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final List<Offer> opened = <Offer>[];
          await tester.pumpWidget(
            _wrap(
              ChatPreview083Screen(args: candidate, onOpenOffer: opened.add),
              user: _customer,
              msgRepo: msgRepo,
              notifRepo: notifRepo,
              jobsRepo: jobsRepo,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<FilledButton>(
                    find.byKey(const Key('chat-083-open-offer-cta')))
                .onPressed,
            isNull,
            reason: 'Job 2048 must reject offer $oId/lead $lId at $viewport',
          );
          expect(opened, isEmpty);
        }
      }

      // 3) Screen refresh on job 2048 (501/2 -> 902/2) blocks tampered offer without copying wrong price
      //    and genuinely new selection (job 2060, 601/7, 310000) opens cleanly
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;

      final List<Offer> openedRefresh = <Offer>[];
      MessagingPreviewArgs activeArgs = base;
      late void Function(MessagingPreviewArgs) updateArgs;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (BuildContext _, StateSetter setState) {
              updateArgs = (MessagingPreviewArgs next) =>
                  setState(() => activeArgs = next);
              return ChatPreview083Screen(
                args: activeArgs,
                onOpenOffer: openedRefresh.add,
              );
            },
          ),
          user: _customer,
          msgRepo: msgRepo,
          notifRepo: notifRepo,
          jobsRepo: jobsRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
                find.byKey(const Key('chat-083-open-offer-cta')))
            .onPressed,
        isNotNull,
      );

      // Refresh same job 2048 with wrong offer 902/2 & tampered amount -> blocked & wrong amount hidden
      updateArgs(
        MessagingPreviewArgs(
          job: base.job,
          offer: makeOffer(offerId: 902, leadId: 2, priceKurus: 490000),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('4.900'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
                find.byKey(const Key('chat-083-open-offer-cta')))
            .onPressed,
        isNull,
      );

      // Refresh to genuine new selection (different job 2060 + offer 601 / lead 7, jobId != leadId) -> works!
      const EscrowJob newJob = EscrowJob(
        id: 2060,
        requestCode: 'US-2060',
        customerId: 1,
        masterId: 2,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Raf montajı',
        description: 'Yeni seçim',
        amountKurus: 310000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
        paymentReference: 'US-2060',
        proName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
        customerName: 'Elif Kaya',
      );
      updateArgs(
        MessagingPreviewArgs(
          job: newJob,
          offer: makeOffer(offerId: 601, leadId: 7, priceKurus: 310000),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('3.100 TL'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-083-open-offer-cta')));
      await tester.pumpAndSettle();
      expect(openedRefresh.single.offerId, 601);
      expect(openedRefresh.single.leadId, 7);
      expect(openedRefresh.single.priceKurus, 310000);

      // Screen refresh on new job 2060 with wrong offer 999/7 -> blocked & preserves 086 attachment access for valid party
      updateArgs(
        MessagingPreviewArgs(
          job: newJob,
          offer: makeOffer(offerId: 999, leadId: 7, priceKurus: 310000),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
                find.byKey(const Key('chat-083-open-offer-cta')))
            .onPressed,
        isNull,
      );

      // 086 still works for party (id: 1) on valid thread
      await tester.tap(find.byKey(const Key('chat-083-attach-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attach-086-sheet-surface')), findsOneWidget);
      expect(find.byKey(const Key('attach-086-guard-note')), findsNothing);
      await tester.tap(find.byKey(const Key('attach-086-cancel-cta')));
      await tester.pumpAndSettle();
    }

    expect(msgRepo.calls, isEmpty);
    expect(notifRepo.calls, isEmpty);
    expect(jobsRepo.calls, isEmpty);
  });
}
