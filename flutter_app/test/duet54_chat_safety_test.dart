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
  bool localSample = false,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: <dynamic>[
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      authControllerProvider.overrideWith(() => _FixedAuthController(user)),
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

// DUET-54. Client-side RC1 preview regression cases, no network.
// This tests the 083 endpoint of the flow. Story delivery needs a separate
// implementation and cannot be inferred from the existence of this screen.
MessagingPreviewArgs _thread({
  int master = 2,
  int? offerOwner,
  int? peer,
  int offerId = 501,
  String marker = 'H1 özel yanıt',
}) {
  final base = _args();
  final isFirst = master == 2;
  final amount = isFirst ? 250000 : 310000;
  return base.copyWith(
    requestAccepted: true,
    peerName: 'Emre Yılmaz',
    peerUserId: peer ?? master,
    job: EscrowJob(
      id: isFirst ? 2048 : 2060,
      requestCode: isFirst ? 'US-2048' : 'US-2060',
      customerId: 1,
      masterId: master,
      category: base.job.category,
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Dolap montajı',
      description: 'Test',
      amountKurus: amount,
      escrowStatus: 'FUNDS_HELD_IN_POOL',
      proName: 'Emre Yılmaz',
      customerName: 'Elif Kaya',
    ),
    offer: Offer(
      offerId: offerId,
      leadId: isFirst ? 2 : 3,
      proUserId: offerOwner ?? master,
      subMerchantId: 'demo_test',
      proDisplayName: 'Emre Yılmaz',
      category: base.offer.category,
      priceKurus: amount,
      estimatedDuration: 'Yarın',
      warrantyLabel: '30 gün işçilik',
      proposalNote: 'Sentetik',
      state: 'PENDING',
    ),
    messages: <SyntheticChatBubble>[
      SyntheticChatBubble(fromCustomer: true, text: marker, timeLabel: '10.23'),
    ],
  );
}

void main() {
  const offerKey = Key('chat-083-open-offer-cta');
  const inputKey = Key('chat-083-input');
  for (final size in const [Size(360, 640), Size(390, 844)]) {
    void check(
      String label,
      AuthUser? viewer,
      MessagingPreviewArgs first,
      Future<void> Function(
              WidgetTester, List<Offer>, void Function(MessagingPreviewArgs))
          verify,
    ) {
      testWidgets('QA50 083 $label $size', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final msg = _RecordingMessagesRepository();
        final notes = _RecordingNotificationsRepository();
        final jobs = _RecordingJobsRepository();
        final opened = <Offer>[];
        var current = first;
        late void Function(MessagingPreviewArgs) update;
        await tester.pumpWidget(_wrap(
          StatefulBuilder(builder: (_, refresh) {
            update = (next) => refresh(() {
                  current = next;
                });
            return ChatPreview083Screen(args: current, onOpenOffer: opened.add);
          }),
          user: viewer,
          msgRepo: msg,
          notifRepo: notes,
          jobsRepo: jobs,
        ));
        await tester.pumpAndSettle();
        addTearDown(() {
          expect(msg.calls, isEmpty);
          expect(notes.calls, isEmpty);
          expect(jobs.calls, isEmpty);
        });
        await verify(tester, opened, update);
        expect(tester.takeException(), isNull);
      });
    }

    Future<void> blocked(WidgetTester t, List<Offer> opened,
        void Function(MessagingPreviewArgs) update) async {
      final button = find.byKey(offerKey);
      if (button.evaluate().isNotEmpty) {
        final action = t.widget<FilledButton>(button).onPressed;
        if (action != null) {
          await t.tap(button);
          await t.pumpAndSettle();
        }
        expect(opened, isEmpty, reason: 'An unrelated offer was exposed.');
        expect(action, isNull, reason: 'Invalid offer must not be enabled.');
      }
      expect(opened, isEmpty);
    }

    Future<void> noAccess(WidgetTester t, List<Offer> opened,
        void Function(MessagingPreviewArgs) update) async {
      await blocked(t, opened, update);
      expect(find.text('H1 özel yanıt'), findsNothing);
      expect(find.byKey(inputKey), findsNothing);
    }

    check('guest', null, _thread(), noAccess);
    check('unrelated account', _otherUser, _thread(), noAccess);
    check(
        'peer ID inconsistent with job', _customer, _thread(peer: 3), blocked);
    check('same name, wrong owner', _customer, _thread(offerOwner: 3), blocked);
    check('invalid offer identity', _customer, _thread(offerId: 0), blocked);
    check('same name, change recipient in place', _customer, _thread(),
        (t, opened, update) async {
      expect(find.text('H1 özel yanıt'), findsOneWidget);
      await t.enterText(find.byKey(inputKey), 'H1 gizli taslak');
      update(_thread(master: 3, offerId: 502, marker: 'H2 özel yanıt'));
      await t.pumpAndSettle();
      expect(find.text('H1 özel yanıt'), findsNothing);
      expect(find.text('H2 özel yanıt'), findsOneWidget);
      expect(
          t.widget<TextField>(find.byKey(inputKey)).controller!.text, isEmpty);
      await t.tap(find.byKey(offerKey));
      await t.pumpAndSettle();
      expect(opened.single.offerId, 502);
      expect(opened.single.proUserId, 3);
      expect(opened.single.priceKurus, 310000);
    });
    check('positive control, preserve selected offer', _customer, _thread(),
        (t, opened, update) async {
      expect(find.text('H1 özel yanıt'), findsOneWidget);
      await t.enterText(find.byKey(inputKey), '1.200 TL');
      await t.tap(find.byKey(const Key('chat-083-send-btn')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(offerKey));
      await t.pumpAndSettle();
      expect(opened.single.offerId, 501);
      expect(opened.single.proUserId, 2);
      expect(opened.single.priceKurus, 250000);
    });
  }
}
