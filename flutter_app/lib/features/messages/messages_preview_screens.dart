import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../jobs/job_models.dart';
import '../jobs/jobs_screen.dart' show JobTracking068Screen;
import '../requests/offer_detail_screen.dart';
import '../requests/offer_models.dart';
import '../profile/settings_preview_screens.dart'
    show kSettingsPreviewNotificationsPath, NotificationPrefsPreview099Screen;
import '../settings/notification_prefs.dart';
import 'inbox_screen.dart' show kInboxPath;

const String _kEmrePhotoAsset = 'assets/brand/ustanomi_hero_marangoz.png';
const String _kAysePhotoAsset = 'assets/brand/ustanomi_sample_ayse.png';

class SyntheticChatBubble {
  const SyntheticChatBubble({
    required this.fromCustomer,
    required this.text,
    required this.timeLabel,
  });

  final bool fromCustomer;
  final String text;
  final String timeLabel;
}

class SyntheticNotificationItem {
  const SyntheticNotificationItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.targetRoute,
    required this.ownerUserId,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String targetRoute;
  final int ownerUserId;
}

/// Access guard for `086`: attachments may only be shared between actual
/// participants of the active conversation/job record (`ownerJobId == job.id`).
bool canShareAttachment086(
  EscrowJob job, {
  required int? viewerUserId,
  required int? counterpartyUserId,
  int? attachmentJobId,
}) {
  if (viewerUserId == null ||
      viewerUserId <= 0 ||
      counterpartyUserId == null ||
      counterpartyUserId <= 0 ||
      viewerUserId == counterpartyUserId) {
    return false;
  }
  final bool viewerIsParty =
      viewerUserId == job.customerId || viewerUserId == job.masterId;
  final bool peerIsParty = counterpartyUserId == job.customerId ||
      counterpartyUserId == job.masterId;
  final bool jobMatches = attachmentJobId == null || attachmentJobId == job.id;
  return viewerIsParty && peerIsParty && jobMatches;
}

/// Access guard for `083`: only an authenticated registered party (`customerId` or
/// `masterId`) whose counterparty [MessagingPreviewArgs.peerUserId] matches the
/// opposite job party may view messages or compose drafts.
bool hasValidChatThreadAccess083(
  MessagingPreviewArgs data, {
  required int? viewerUserId,
}) {
  if (viewerUserId == null || viewerUserId <= 0) return false;
  final EscrowJob job = data.job;
  final int? masterId = job.masterId;
  if (job.id <= 0 ||
      job.customerId <= 0 ||
      masterId == null ||
      masterId <= 0 ||
      job.customerId == masterId) {
    return false;
  }
  final bool viewerIsCustomer = viewerUserId == job.customerId;
  final bool viewerIsMaster = viewerUserId == masterId;
  if (!viewerIsCustomer && !viewerIsMaster) return false;
  final int expectedPeerId = viewerIsCustomer ? masterId : job.customerId;
  if (data.peerUserId <= 0 || data.peerUserId != expectedPeerId) return false;
  return canShareAttachment086(
    job,
    viewerUserId: viewerUserId,
    counterpartyUserId: data.peerUserId,
  );
}

class ChatOfferSelectionBinding083 {
  const ChatOfferSelectionBinding083({
    required this.jobId,
    required this.leadId,
    required this.offerId,
    this.amountKurus,
  });

  final int jobId;
  final int leadId;
  final int offerId;
  final int? amountKurus;
}

/// Canonical selection bindings from the local synthetic selection source
/// (never derived from incoming `Offer` fields). Note `jobId != leadId` (`2048 != 2`).
const Map<int, ChatOfferSelectionBinding083> _kSyntheticSelectionSource083 =
    <int, ChatOfferSelectionBinding083>{
  2048: ChatOfferSelectionBinding083(jobId: 2048, leadId: 2, offerId: 501),
};

/// Offer guard for `083`: an offer may only be opened when thread access holds,
/// IDs and amount are positive, `offer.proUserId` matches `job.masterId`,
/// non-zero `job.amountKurus` matches `offer.priceKurus`, and the offer matches
/// the selection source binding (`job -> lead -> offer`).
bool isValidChatOffer083(
  MessagingPreviewArgs data, {
  required int? viewerUserId,
}) {
  if (!hasValidChatThreadAccess083(data, viewerUserId: viewerUserId)) {
    return false;
  }
  final Offer o = data.offer;
  final EscrowJob job = data.job;
  if (o.offerId <= 0 ||
      o.leadId <= 0 ||
      o.proUserId <= 0 ||
      o.priceKurus <= 0) {
    return false;
  }
  if (o.proUserId != job.masterId) return false;
  if (job.amountKurus > 0 && o.priceKurus != job.amountKurus) return false;
  final String stateUpper = o.state.toUpperCase();
  if (stateUpper == 'WITHDRAWN' || stateUpper == 'REJECTED') return false;

  if (data.selectedJobId != null && data.selectedJobId != job.id) {
    return false;
  }
  if (data.selectedLeadId != null &&
      (data.selectedLeadId! <= 0 || o.leadId != data.selectedLeadId)) {
    return false;
  }
  if (data.selectedOfferId != null &&
      (data.selectedOfferId! <= 0 || o.offerId != data.selectedOfferId)) {
    return false;
  }
  if (data.selectedLeadId == null && data.selectedOfferId == null) {
    final ChatOfferSelectionBinding083? canonical =
        _kSyntheticSelectionSource083[job.id];
    if (canonical != null &&
        (o.leadId != canonical.leadId || o.offerId != canonical.offerId)) {
      return false;
    }
  }
  return true;
}

/// Access guard for `087`: a notification record opens ONLY when signed-in
/// [viewerUserId] owns [item] and its deep link is a safe internal route.
bool canOpenNotification087(
  SyntheticNotificationItem item, {
  required int? viewerUserId,
}) {
  if (viewerUserId == null || viewerUserId <= 0) return false;
  if (viewerUserId != item.ownerUserId) return false;
  final String route = item.targetRoute.trim();
  if (!route.startsWith('/') ||
      route.startsWith('//') ||
      route.contains('..')) {
    return false;
  }
  return true;
}

/// Shared isolated synthetic state for `081`–`087`.
/// Never touches `MessagesRepository`, `JobsRepository`, `OffersRepository`,
/// `ApiClient`, or live delete/send endpoints.
class MessagingPreviewArgs {
  const MessagingPreviewArgs({
    required this.job,
    required this.offer,
    this.selectedJobId,
    this.selectedLeadId,
    this.selectedOfferId,
    this.requestAccepted = false,
    this.readReceiptSent = false,
    this.threadHiddenInInbox = false,
    this.muted = false,
    this.peerName = 'Emre Yılmaz',
    this.peerUserId = 2,
    this.requestPreviewText = 'Ölçüleri paylaşabilir misiniz?',
    this.messages = const <SyntheticChatBubble>[
      SyntheticChatBubble(
        fromCustomer: true,
        text: 'Üç kapak için fiyat alabilir miyim?',
        timeLabel: '10.23',
      ),
      SyntheticChatBubble(
        fromCustomer: false,
        text: 'Menteşeleriniz hazır mı?',
        timeLabel: '10.24',
      ),
      SyntheticChatBubble(
        fromCustomer: true,
        text: 'Evet, kapaklar ve menteşeler hazır.',
        timeLabel: '10.25',
      ),
      SyntheticChatBubble(
        fromCustomer: false,
        text: 'Yarın saat 10.00 uygun. İşçilik ve ulaşım dahil 2.500 TL.',
        timeLabel: '10.26',
      ),
    ],
    this.notifications = const <SyntheticNotificationItem>[
      SyntheticNotificationItem(
        id: 'n1',
        icon: Icons.credit_card_outlined,
        title: 'Yeni teklif aldın',
        subtitle: '2.500 TL · 5 dk önce',
        targetRoute: '/requests/2/offers',
        ownerUserId: 1,
      ),
      SyntheticNotificationItem(
        id: 'n2',
        icon: Icons.access_time_rounded,
        title: 'Randevun onaylandı',
        subtitle: 'Yarın 10.00',
        targetRoute: '/jobs/2048?preview=1',
        ownerUserId: 1,
      ),
      SyntheticNotificationItem(
        id: 'n3',
        icon: Icons.star_rounded,
        title: 'Deneyimini değerlendir',
        subtitle: 'Tamamlanan iş',
        targetRoute: '/jobs/preview/rate',
        ownerUserId: 1,
      ),
      SyntheticNotificationItem(
        id: 'n4',
        icon: Icons.lock_outline_rounded,
        title: 'Güvenlik bildirimi',
        subtitle: 'Yeni cihazdan giriş',
        targetRoute: kNotifPrefsPath,
        ownerUserId: 1,
      ),
    ],
  });

  final EscrowJob job;
  final Offer offer;
  final int? selectedJobId;
  final int? selectedLeadId;
  final int? selectedOfferId;
  final bool requestAccepted;
  final bool readReceiptSent;
  final bool threadHiddenInInbox;
  final bool muted;
  final String peerName;
  final int peerUserId;
  final String requestPreviewText;
  final List<SyntheticChatBubble> messages;
  final List<SyntheticNotificationItem> notifications;

  MessagingPreviewArgs copyWith({
    EscrowJob? job,
    Offer? offer,
    int? selectedJobId,
    int? selectedLeadId,
    int? selectedOfferId,
    bool? requestAccepted,
    bool? readReceiptSent,
    bool? threadHiddenInInbox,
    bool? muted,
    String? peerName,
    int? peerUserId,
    String? requestPreviewText,
    List<SyntheticChatBubble>? messages,
    List<SyntheticNotificationItem>? notifications,
  }) {
    final EscrowJob nextJob = job ?? this.job;
    final Offer nextOffer = offer ?? this.offer;
    final bool jobChanged = nextJob.id != this.job.id;
    final bool hasExplicitBinding = selectedJobId != null ||
        selectedLeadId != null ||
        selectedOfferId != null;

    int? nextSelectedJobId = selectedJobId;
    int? nextSelectedLeadId = selectedLeadId;
    int? nextSelectedOfferId = selectedOfferId;

    if (!hasExplicitBinding) {
      if (!jobChanged || offer == null) {
        // Same job (e.g. copyWith(offer: tampered)) or job swap without new offer:
        // preserve selection binding from the original source, never nextOffer.
        nextSelectedJobId = this.selectedJobId ?? this.job.id;
        nextSelectedLeadId = this.selectedLeadId ?? this.offer.leadId;
        nextSelectedOfferId = this.selectedOfferId ?? this.offer.offerId;
      } else {
        // Both job and offer replaced together (genuine new job selection).
        nextSelectedJobId = nextJob.id;
        nextSelectedLeadId = null;
        nextSelectedOfferId = null;
      }
    }

    return MessagingPreviewArgs(
      job: nextJob,
      offer: nextOffer,
      selectedJobId: nextSelectedJobId,
      selectedLeadId: nextSelectedLeadId,
      selectedOfferId: nextSelectedOfferId,
      requestAccepted: requestAccepted ?? this.requestAccepted,
      readReceiptSent: readReceiptSent ?? this.readReceiptSent,
      threadHiddenInInbox: threadHiddenInInbox ?? this.threadHiddenInInbox,
      muted: muted ?? this.muted,
      peerName: peerName ?? this.peerName,
      peerUserId: peerUserId ?? this.peerUserId,
      requestPreviewText: requestPreviewText ?? this.requestPreviewText,
      messages: messages ?? this.messages,
      notifications: notifications ?? this.notifications,
    );
  }
}

MessagingPreviewArgs? _resolveMessagingArgs(
  WidgetRef ref,
  MessagingPreviewArgs? explicit, {
  bool watch = true,
}) {
  if (explicit != null) return explicit;
  final bool localSample = watch
      ? ref.watch(localSampleMediaProvider)
      : ref.read(localSampleMediaProvider);
  if (!localSample) return null;
  return const MessagingPreviewArgs(
    selectedJobId: 2048,
    selectedLeadId: 2,
    selectedOfferId: 501,
    job: EscrowJob(
      id: 2048,
      requestCode: 'US-2048',
      customerId: 1,
      masterId: 2,
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Dolap montajı',
      description: 'Üç kapağın montajı ve menteşe ayarı.',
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
      proposalNote: 'Üç kapak montajı ve menteşe ayarı.',
      state: 'PENDING',
      leadTitle: 'Dolap montajı',
      proVerified: true,
    ),
  );
}

String _formatTl081(int kurus) {
  if (kurus % 100 == 0) {
    final String whole = '${kurus ~/ 100}';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write('.');
      out.write(whole[i]);
    }
    return '$out TL';
  }
  return UstanomiDomain.formatMoneyFromKurus(kurus);
}

Widget? _messagesNavBar(BuildContext context) {
  final GoRouter? router = GoRouter.maybeOf(context);
  if (router == null) return null;
  return FloatingNavBar(
    items: const <FloatingNavItem>[
      FloatingNavItem(
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
          label: 'Ana Sayfa'),
      FloatingNavItem(
          icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
      FloatingNavItem(
          icon: Icons.chat_bubble_outline_rounded,
          selectedIcon: Icons.chat_bubble_rounded,
          label: 'Gelen kutusu'),
      FloatingNavItem(
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          label: 'Profil'),
    ],
    selectedIndex: 2,
    onSelect: (int idx) {
      switch (idx) {
        case 0:
          router.go('/feed');
        case 1:
          router.go('/explore');
        case 2:
          router.go(kInboxPath);
        case 3:
          router.go('/profile');
      }
    },
    onAction: () => showCreateSheet(context),
    actionTooltip: 'Oluştur',
  );
}

/// 081: Gelen kutusu — mesajlar, teklifler ve işlem bildirimleri aynı alanda; `İşlerimi aç → 068`.
class InboxPreview081Screen extends ConsumerWidget {
  const InboxPreview081Screen({
    super.key,
    this.args,
    this.onOpenJobs,
    this.onOpenRequests,
    this.onOpenChat,
    this.onOpenNotifications,
  });

  final MessagingPreviewArgs? args;
  final ValueChanged<EscrowJob>? onOpenJobs;
  final ValueChanged<MessagingPreviewArgs>? onOpenRequests;
  final ValueChanged<MessagingPreviewArgs>? onOpenChat;
  final ValueChanged<MessagingPreviewArgs>? onOpenNotifications;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final MessagingPreviewArgs? data = _resolveMessagingArgs(ref, args);

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Gelen kutusu',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.mail_outline_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Gelen kutusu önizlemesi için geçerli oturum seçilmedi.',
          ),
        ),
      );
    }

    final GoRouter? router = GoRouter.maybeOf(context);
    final int pendingCount = data.requestAccepted ? 1 : 2;

    void openNotifications() {
      if (onOpenNotifications != null) {
        onOpenNotifications!(data);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NotificationsPreview087Screen(args: data),
          ),
        );
      }
    }

    void openRequests() {
      if (onOpenRequests != null) {
        onOpenRequests!(data);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MessageRequestsPreview082Screen(args: data),
          ),
        );
      }
    }

    void openChat() {
      if (onOpenChat != null) {
        onOpenChat!(data);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ChatPreview083Screen(args: data),
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: const Text(
          'Gelen kutusu',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('inbox-081-bell-btn'),
            tooltip: 'Bildirimler',
            icon: Icon(Icons.notifications_none_rounded, color: c.textPrimary),
            onPressed: openNotifications,
          ),
        ],
      ),
      bottomNavigationBar: _messagesNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: <Widget>[
                Text(
                  'Bekleyen $pendingCount yeni işlem',
                  key: const Key('inbox-081-pending-summary'),
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        key: const Key('inbox-081-offers-row'),
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text(
                          'Taleplerim ve teklifler',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '2 teklif geldi',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            content: Text(
                              '${data.job.title} (${data.job.requestCode}) için teklifler hazır.',
                            ),
                          ),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('inbox-081-notifications-row'),
                        leading: Icon(Icons.notifications_none_rounded,
                            color: c.textMuted),
                        title: const Text(
                          'Bildirimler',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '3 yeni bildirim',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: openNotifications,
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('inbox-081-requests-row'),
                        leading: Icon(Icons.chat_bubble_outline_rounded,
                            color: c.textMuted),
                        title: const Text(
                          'Mesaj istekleri',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          data.requestAccepted
                              ? 'Bekleyen istek yok'
                              : '1 yeni istek',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: openRequests,
                      ),
                      if (!data.threadHiddenInInbox) ...<Widget>[
                        Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: c.borderSubtle),
                        ListTile(
                          key: const Key('inbox-081-emre-row'),
                          leading: CircleAvatar(
                            radius: 20,
                            backgroundImage: const AssetImage(_kEmrePhotoAsset),
                            backgroundColor: c.bgElevated,
                          ),
                          title: Text(
                            data.peerName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            'Yarın saat 10.00 uygun.',
                            style: TextStyle(color: c.textMuted, fontSize: 13),
                          ),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: openChat,
                        ),
                      ],
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('inbox-081-ayse-row'),
                        leading: CircleAvatar(
                          radius: 20,
                          backgroundImage: const AssetImage(_kAysePhotoAsset),
                          backgroundColor: c.bgElevated,
                        ),
                        title: const Text(
                          'Ayşe Demir',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Sipariş bilgisi için teşekkürler.',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Temsili önizleme: Ayşe Demir ile örnek sohbet.',
                            ),
                          ),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('inbox-081-pro-panel-row'),
                        leading: Icon(Icons.build_outlined, color: c.textMuted),
                        title: const Text(
                          'Usta paneli',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => router?.go('/requests?tab=0'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('inbox-081-open-jobs-cta'),
                onPressed: () {
                  if (onOpenJobs != null) {
                    onOpenJobs!(data.job);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => JobTracking068Screen(
                          jobId: data.job.id,
                          initialJob: data.job,
                          isSyntheticPreview: true,
                        ),
                      ),
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('İşlerimi aç'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 082: Mesaj istekleri — kabul etmeden okundu bilgisi gitmez (`kabul → 083`).
class MessageRequestsPreview082Screen extends ConsumerWidget {
  const MessageRequestsPreview082Screen({
    super.key,
    this.args,
    this.onAccepted,
    this.onRejected,
  });

  final MessagingPreviewArgs? args;
  final ValueChanged<MessagingPreviewArgs>? onAccepted;
  final VoidCallback? onRejected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final MessagingPreviewArgs? data = _resolveMessagingArgs(ref, args);

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Mesaj istekleri',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.mark_chat_unread_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Mesaj istekleri için geçerli veri bulunamadı.',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Mesaj istekleri',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Yeni kişilerden gelen ileti önce istekler alanına düşer.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _messagesNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                const Text(
                  'Kabul etmeden okundu bilgisi gitmez.',
                  key: Key('requests-082-read-receipt-note'),
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        leading: CircleAvatar(
                          radius: 20,
                          backgroundImage: const AssetImage(_kEmrePhotoAsset),
                          backgroundColor: c.bgElevated,
                        ),
                        title: Text(
                          data.peerName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          data.requestPreviewText,
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('requests-082-reject-row'),
                        leading:
                            Icon(Icons.close_rounded, color: c.accentCoral),
                        title: Text(
                          'İsteği reddet',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.accentCoral,
                          ),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () {
                          if (onRejected != null) {
                            onRejected!();
                          } else {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Temsili önizleme: istek yerel görünümde kapatıldı.',
                                ),
                              ),
                            );
                            Navigator.of(context).maybePop();
                          }
                        },
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('requests-082-report-row'),
                        leading: Icon(Icons.outlined_flag_rounded,
                            color: c.accentCoral),
                        title: Text(
                          'Bildir',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.accentCoral,
                          ),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Temsili önizleme: bildirim gerçek şikâyet göndermez.',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('requests-082-accept-cta'),
                onPressed: () {
                  final MessagingPreviewArgs accepted = data.copyWith(
                    requestAccepted: true,
                    readReceiptSent: true,
                  );
                  if (onAccepted != null) {
                    onAccepted!(accepted);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChatPreview083Screen(args: accepted),
                      ),
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Mesajı kabul et'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 083: Sohbet (Emre Yılmaz) — sohbette fiyat yazmak teklifi değiştirmez; `Teklifi aç → 051`.
class ChatPreview083Screen extends ConsumerStatefulWidget {
  const ChatPreview083Screen({
    super.key,
    this.args,
    this.onOpenOffer,
    this.onDeletedToInbox,
  });

  final MessagingPreviewArgs? args;
  final ValueChanged<Offer>? onOpenOffer;
  final ValueChanged<MessagingPreviewArgs>? onDeletedToInbox;

  @override
  ConsumerState<ChatPreview083Screen> createState() =>
      _ChatPreview083ScreenState();
}

class _ChatPreview083ScreenState extends ConsumerState<ChatPreview083Screen> {
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<SyntheticChatBubble> _localMessages = const <SyntheticChatBubble>[];
  String? _activeThreadKey;
  ChatOfferSelectionBinding083? _pinnedSelection;
  bool _muted = false;

  @override
  void dispose() {
    _scrollController.dispose();
    _composer.dispose();
    super.dispose();
  }

  String _threadKeyFor(MessagingPreviewArgs data, int? viewerId) =>
      '${viewerId ?? 0}:${data.job.id}:${data.job.customerId}:${data.job.masterId}:${data.peerUserId}';

  void _pinValidSelectionIfNeeded(
      MessagingPreviewArgs data, int? viewerId) {
    if (_pinnedSelection != null && _pinnedSelection!.jobId == data.job.id) {
      return;
    }
    if (isValidChatOffer083(data, viewerUserId: viewerId)) {
      _pinnedSelection = ChatOfferSelectionBinding083(
        jobId: data.job.id,
        leadId: data.offer.leadId,
        offerId: data.offer.offerId,
        amountKurus: data.offer.priceKurus,
      );
    }
  }

  void _resetForThread(MessagingPreviewArgs data, String key, int? viewerId) {
    _activeThreadKey = key;
    _localMessages = List<SyntheticChatBubble>.of(data.messages);
    _muted = data.muted;
    _pinnedSelection = null;
    _pinValidSelectionIfNeeded(data, viewerId);
  }

  @override
  void didUpdateWidget(covariant ChatPreview083Screen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final MessagingPreviewArgs? next =
        _resolveMessagingArgs(ref, widget.args, watch: false);
    if (next == null) {
      if (_composer.text.isNotEmpty) _composer.clear();
      _localMessages = const <SyntheticChatBubble>[];
      _activeThreadKey = null;
      _pinnedSelection = null;
      return;
    }
    final int? viewerId = ref.read(authControllerProvider).user?.id;
    final String nextKey = _threadKeyFor(next, viewerId);
    if (_activeThreadKey != nextKey) {
      if (_composer.text.isNotEmpty) _composer.clear();
      _resetForThread(next, nextKey, viewerId);
    } else {
      _pinValidSelectionIfNeeded(next, viewerId);
    }
  }

  void _appendLocalMessage() {
    final String text = _composer.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _localMessages.add(
        SyntheticChatBubble(
          fromCustomer: true,
          text: text,
          timeLabel: '10.27',
        ),
      );
      _composer.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (prev?.user?.id != next.user?.id) {
        if (_composer.text.isNotEmpty) _composer.clear();
        final MessagingPreviewArgs? cur =
            _resolveMessagingArgs(ref, widget.args, watch: false);
        if (cur != null) {
          setState(() {
            _resetForThread(
                cur, _threadKeyFor(cur, next.user?.id), next.user?.id);
          });
        } else {
          setState(() {
            _activeThreadKey = null;
            _pinnedSelection = null;
            _localMessages = const <SyntheticChatBubble>[];
          });
        }
      }
    });

    final MessagingPreviewArgs? data = _resolveMessagingArgs(ref, widget.args);
    final int? viewerId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title:
              const Text('Sohbet', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Sohbet önizlemesi için geçerli konuşma bulunamadı.',
          ),
        ),
      );
    }

    if (!hasValidChatThreadAccess083(data, viewerUserId: viewerId)) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title:
              const Text('Sohbet', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        bottomNavigationBar: _messagesNavBar(context),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: EmptyState(
              key: const Key('chat-083-access-guard'),
              icon: Icons.lock_outline_rounded,
              title: viewerId == null
                  ? 'Sohbet için giriş gerekir.'
                  : 'Bu sohbete erişilemiyor.',
              message:
                  'Sohbet içeriği ve teklif yalnızca işin kayıtlı taraflarına gösterilir.',
            ),
          ),
        ),
      );
    }

    final String nextKey = _threadKeyFor(data, viewerId);
    if (_activeThreadKey != nextKey) {
      _resetForThread(data, nextKey, viewerId);
    } else {
      _pinValidSelectionIfNeeded(data, viewerId);
    }

    final EscrowJob job = data.job;
    final Offer lockedOffer = data.offer;
    final ChatOfferSelectionBinding083? pinned = _pinnedSelection;
    final bool matchesPinned = pinned == null ||
        (pinned.jobId == job.id &&
            lockedOffer.offerId == pinned.offerId &&
            lockedOffer.leadId == pinned.leadId &&
            (pinned.amountKurus == null ||
                lockedOffer.priceKurus == pinned.amountKurus));
    final bool offerValid =
        isValidChatOffer083(data, viewerUserId: viewerId) && matchesPinned;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: Text(
          data.peerName,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('chat-083-more-options'),
            tooltip: 'Sohbet seçenekleri',
            icon: Icon(Icons.more_horiz_rounded, color: c.textPrimary),
            onPressed: () async {
              await showChatOptions084Sheet(
                context,
                data.copyWith(muted: _muted, messages: _localMessages),
                onToggleMute: () {
                  setState(() => _muted = !_muted);
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(_muted
                          ? 'Bildirimler bu önizleme için sessize alındı.'
                          : 'Bildirimler açıldı.'),
                    ),
                  );
                },
                onDeleted: (MessagingPreviewArgs hidden) {
                  if (widget.onDeletedToInbox != null) {
                    widget.onDeletedToInbox!(hidden);
                  } else {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => InboxPreview081Screen(args: hidden),
                      ),
                    );
                  }
                },
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: _messagesNavBar(context),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 22,
                  backgroundImage: const AssetImage(_kEmrePhotoAsset),
                  backgroundColor: c.bgElevated,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${job.title} · ${job.requestCode}',
                        key: const Key('chat-083-job-code'),
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      InkWell(
                        key: const Key('chat-083-open-job-link'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => JobTracking068Screen(
                              jobId: job.id,
                              initialJob: job,
                              isSyntheticPreview: true,
                            ),
                          ),
                        ),
                        child: Text(
                          'İş ayrıntısını aç',
                          style: TextStyle(
                            color: c.amberText,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              children: <Widget>[
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'BUGÜN',
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
                for (final SyntheticChatBubble b in _localMessages)
                  Align(
                    alignment: b.fromCustomer
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      constraints: const BoxConstraints(maxWidth: 270),
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      decoration: BoxDecoration(
                        color: b.fromCustomer
                            ? const Color(0xFFF6E2B3)
                            : c.bgSurface,
                        borderRadius: BorderRadius.circular(18),
                        border: b.fromCustomer
                            ? null
                            : Border.all(color: c.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              b.text,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            b.timeLabel,
                            style: TextStyle(
                                color: c.textMuted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Material(
              color: c.bgSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: BorderSide(color: c.borderSubtle),
              ),
              child: Row(
                children: <Widget>[
                  IconButton(
                    key: const Key('chat-083-attach-btn'),
                    tooltip: 'Ek gönder',
                    icon: Icon(Icons.add_rounded, color: c.textMuted),
                    onPressed: () => showChatAttachment086Sheet(
                      context,
                      data,
                      viewerUserId: viewerId,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('chat-083-input'),
                      controller: _composer,
                      decoration: const InputDecoration(
                        hintText: 'Mesaj yaz...',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _appendLocalMessage(),
                    ),
                  ),
                  IconButton(
                    key: const Key('chat-083-send-btn'),
                    tooltip: 'Önizleme iletisi ekle',
                    icon: Icon(Icons.keyboard_arrow_up_rounded,
                        color: c.textMuted),
                    onPressed: _appendLocalMessage,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              offerValid
                  ? 'Fiyat değişikliği sohbette yazılabilir. İşe yansıması için teklif onayı gerekir (${_formatTl081(lockedOffer.priceKurus)}).'
                  : 'Geçerli teklif doğrulanamadı.',
              key: const Key('chat-083-price-lock-note'),
              style: TextStyle(
                color: offerValid ? c.textMuted : c.accentCoral,
                fontSize: 11.5,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('chat-083-open-offer-cta'),
                onPressed: offerValid
                    ? () {
                        if (widget.onOpenOffer != null) {
                          widget.onOpenOffer!(lockedOffer);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => OfferDetailScreen(
                                offer: lockedOffer,
                                mode: OfferDetailMode.detail,
                                leadTitle: job.title,
                              ),
                            ),
                          );
                        }
                      }
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Teklifi aç'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 084: Sohbet seçenekleri — sağ üst menüden açılır; `Sohbete dön → 083`, `Sohbeti sil → 085`.
Future<void> showChatOptions084Sheet(
  BuildContext context,
  MessagingPreviewArgs data, {
  VoidCallback? onToggleMute,
  ValueChanged<MessagingPreviewArgs>? onDeleted,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheetCtx) {
      final UstanomiColors c = sheetCtx.colors;
      final double vh = MediaQuery.sizeOf(sheetCtx).height;
      final double minSheetH = (vh * 0.73).clamp(0.0, vh * 0.78);
      final double rowPad = vh >= 720 ? 8.0 : 3.0;
      final double headerGap = vh >= 720 ? 22.0 : 12.0;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: minSheetH,
            maxHeight: vh * 0.79,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              key: const Key('chat-084-sheet-surface'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Text(
                          'Sohbet seçenekleri',
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          data.peerName,
                          style: TextStyle(color: c.textMuted, fontSize: 13.5),
                        ),
                        SizedBox(height: headerGap),
                        ListTile(
                          key: const Key('chat-084-profile-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.person_outline_rounded,
                              color: c.amberText),
                          title: const Text('Profili gör',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Temsili önizleme: ${data.peerName} profili (${data.offer.proHandle ?? 'usta'}).',
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('chat-084-mute-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.notifications_none_rounded,
                              color: c.amberText),
                          title: Text(
                            data.muted
                                ? 'Bildirimleri aç'
                                : 'Bildirimleri sessize al',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            onToggleMute?.call();
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('chat-084-report-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.outlined_flag_rounded,
                              color: c.accentCoral),
                          title: Text('Mesajı bildir',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: c.accentCoral)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Temsili önizleme: şikâyet kaydı gerçek sunucuya gönderilmez.',
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('chat-084-block-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading:
                              Icon(Icons.close_rounded, color: c.accentCoral),
                          title: Text('Engelle',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: c.accentCoral)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Temsili önizleme: ${data.peerName} engelleme onay gerektirir.',
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('chat-084-delete-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.delete_outline_rounded,
                              color: c.accentCoral),
                          title: Text('Sohbeti sil',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: c.accentCoral)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () async {
                            Navigator.of(sheetCtx).pop();
                            final bool confirmed =
                                await showDeleteChat085Dialog(context, data);
                            if (confirmed) {
                              onDeleted?.call(
                                  data.copyWith(threadHiddenInInbox: true));
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('chat-084-back-cta'),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  child: const Text('Sohbete dön'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 085: Sohbet silinsin mi? — silme kapsamı onaydan önce açıklanır; `Vazgeç` ile iptal edilebilir (`Sohbeti sil → 081`).
Future<bool> showDeleteChat085Dialog(
  BuildContext context,
  MessagingPreviewArgs data,
) async {
  final bool? res = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext dlgCtx) {
      final UstanomiColors c = dlgCtx.colors;
      return Dialog(
        backgroundColor: c.bgPrimary,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: c.accentCoral.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.info_outline_rounded,
                      color: c.accentCoral, size: 26),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                container: true,
                child: const Text(
                  'Sohbet silinsin mi?',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                container: true,
                child: Text(
                  'Konuşma gelen kutusundan kaldırılacak. İş kayıtları ayrıca saklanır.',
                  key: const Key('delete-085-scope-note'),
                  style: TextStyle(color: c.textMuted, fontSize: 13.5),
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 18,
                  backgroundImage: const AssetImage(_kEmrePhotoAsset),
                  backgroundColor: c.bgElevated,
                ),
                title: Text(
                  data.peerName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  data.job.requestCode,
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
              ),
              Divider(height: 1, color: c.borderSubtle),
              ListTile(
                key: const Key('delete-085-cancel-row'),
                contentPadding: EdgeInsets.zero,
                leading:
                    Icon(Icons.arrow_back_rounded, color: c.textMuted),
                title: const Text('Vazgeç',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                trailing:
                    Icon(Icons.chevron_right_rounded, color: c.textMuted),
                onTap: () => Navigator.of(dlgCtx).pop(false),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('delete-085-confirm-cta'),
                onPressed: () => Navigator.of(dlgCtx).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.accentCoral,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
                child: const Text('Sohbeti sil'),
              ),
            ],
          ),
        ),
      );
    },
  );
  return res ?? false;
}

/// 086: Ek gönder — yalnız konuşma taraflarına ait iş dosyaları paylaşılır (`Vazgeç → 083`).
Future<void> showChatAttachment086Sheet(
  BuildContext context,
  MessagingPreviewArgs data, {
  required int? viewerUserId,
  int? attachmentJobId,
}) async {
  final bool allowed = canShareAttachment086(
    data.job,
    viewerUserId: viewerUserId,
    counterpartyUserId: data.peerUserId,
    attachmentJobId: attachmentJobId,
  );

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheetCtx) {
      final UstanomiColors c = sheetCtx.colors;
      final double vh = MediaQuery.sizeOf(sheetCtx).height;
      final double minSheetH = (vh * 0.64).clamp(0.0, vh * 0.78);
      final double rowPad = vh >= 720 ? 8.0 : 4.0;
      final double headerGap = vh >= 720 ? 22.0 : 12.0;

      void selectAttachment(String kind) {
        Navigator.of(sheetCtx).pop();
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            key: const Key('attach-086-synthetic-notice'),
            content: Text(
              'Temsili önizleme: "$kind" gerçek yükleme/gönderim yapmaz (${data.job.requestCode}).',
            ),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: minSheetH,
            maxHeight: vh * 0.79,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              key: const Key('attach-086-sheet-surface'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Text(
                          'Ek gönder',
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${data.peerName} ile konuşma',
                          style: TextStyle(color: c.textMuted, fontSize: 13.5),
                        ),
                        SizedBox(height: headerGap),
                        ListTile(
                          key: const Key('attach-086-media-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.photo_library_outlined,
                              color: c.amberText),
                          title: const Text('Fotoğraf veya video',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          enabled: allowed,
                          onTap: allowed
                              ? () => selectAttachment('Fotoğraf veya video')
                              : null,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('attach-086-camera-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.videocam_outlined,
                              color: c.amberText),
                          title: const Text('Kamera',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          enabled: allowed,
                          onTap: allowed
                              ? () => selectAttachment('Kamera')
                              : null,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('attach-086-doc-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.description_outlined,
                              color: c.amberText),
                          title: const Text('İş belgesi',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          enabled: allowed,
                          onTap: allowed
                              ? () => selectAttachment('İş belgesi')
                              : null,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('attach-086-offer-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.build_outlined,
                              color: c.amberText),
                          title: const Text('Teklif kartı',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          enabled: allowed,
                          onTap: allowed
                              ? () => selectAttachment('Teklif kartı')
                              : null,
                        ),
                        if (!allowed) ...<Widget>[
                          const SizedBox(height: 10),
                          Text(
                            'Yalnız konuşma taraflarına ait iş dosyaları paylaşılır.',
                            key: const Key('attach-086-guard-note'),
                            style: TextStyle(
                              color: c.accentCoral,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('attach-086-cancel-cta'),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  child: const Text('Vazgeç'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 087: Bildirimler — bildirime dokunulduğunda ilgili kayıt izin kontrolünden sonra açılır (`Tercihleri düzenle → 099`).
class NotificationsPreview087Screen extends ConsumerWidget {
  const NotificationsPreview087Screen({
    super.key,
    this.args,
    this.onNotificationOpened,
    this.onEditPreferences,
  });

  final MessagingPreviewArgs? args;
  final ValueChanged<SyntheticNotificationItem>? onNotificationOpened;
  final VoidCallback? onEditPreferences;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final MessagingPreviewArgs? data = _resolveMessagingArgs(ref, args);
    final int? viewerId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final GoRouter? router = GoRouter.maybeOf(context);

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Bildirimler',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.notifications_none_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Bildirimler önizlemesi için geçerli hesap bulunamadı.',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Bildirimler',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Bildirime dokunulduğunda ilgili kayıt izin kontrolünden sonra açılır.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _messagesNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                const Text(
                  'Bugün',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0;
                          i < data.notifications.length;
                          i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                              color: c.borderSubtle),
                        ListTile(
                          key: Key(
                              'notif-087-item-${data.notifications[i].id}'),
                          leading: Icon(data.notifications[i].icon,
                              color: c.amberText),
                          title: Text(
                            data.notifications[i].title,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            data.notifications[i].subtitle,
                            style: TextStyle(color: c.textMuted, fontSize: 13),
                          ),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            final SyntheticNotificationItem item =
                                data.notifications[i];
                            if (!canOpenNotification087(item,
                                viewerUserId: viewerId)) {
                              ScaffoldMessenger.maybeOf(context)
                                  ?.showSnackBar(
                                const SnackBar(
                                  key: Key('notif-087-access-denied'),
                                  content: Text(
                                    'Bu bildirimi açmak için ilgili kayıt yetkisi gerekir.',
                                  ),
                                ),
                              );
                              return;
                            }
                            if (onNotificationOpened != null) {
                              onNotificationOpened!(item);
                            } else {
                              ScaffoldMessenger.maybeOf(context)
                                  ?.showSnackBar(
                                SnackBar(
                                  key: Key(
                                      'notif-087-opened-${item.id}'),
                                  content: Text(
                                    'Yetki doğrulandı: "${item.title}" kaydı açılabilir (${item.targetRoute}).',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('notif-087-prefs-cta'),
                onPressed: () {
                  if (onEditPreferences != null) {
                    onEditPreferences!();
                  } else if (router != null) {
                    router.push(kSettingsPreviewNotificationsPath);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const NotificationPrefsPreview099Screen(),
                      ),
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Tercihleri düzenle'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
