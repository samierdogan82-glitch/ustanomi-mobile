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
import '../messages/inbox_screen.dart' show kInboxPath;
import 'job_models.dart';
import 'jobs_screen.dart' show JobTracking068Screen;

const String _kProPhotoAsset = 'assets/brand/ustanomi_hero_marangoz.png';

enum BankPayoutMatchStatus { pending, mismatched, matched }

/// Provider/bank payout transfer verification record for `079` → `080`.
class BankTransferMatch {
  const BankTransferMatch({
    required this.status,
    required this.requestCode,
    required this.payoutAmountKurus,
    required this.matchedProId,
    required this.bankRecordCode,
  });

  final BankPayoutMatchStatus status;
  final String requestCode;
  final int payoutAmountKurus;
  final int matchedProId;
  final String bankRecordCode;
}

/// Pure partial-refund share result (`077`: provider confirmation required;
/// platform/pro shares computed strictly on the remaining amount).
class PartialRefundCalculation {
  const PartialRefundCalculation({
    required this.totalKurus,
    required this.confirmedRefundKurus,
    required this.remainingKurus,
    required this.remainingSplit,
    required this.providerVerified,
  });

  final int totalKurus;
  final int confirmedRefundKurus;
  final int remainingKurus;
  final EscrowSplitResult remainingSplit;
  final bool providerVerified;
}

PartialRefundCalculation calculatePartialRefund077(
  int totalKurus,
  int requestedRefundKurus, {
  required bool providerVerified,
}) {
  final int validRefund = providerVerified &&
          requestedRefundKurus > 0 &&
          requestedRefundKurus <= totalKurus
      ? requestedRefundKurus
      : 0;
  final int remaining = totalKurus - validRefund;
  return PartialRefundCalculation(
    totalKurus: totalKurus,
    confirmedRefundKurus: validRefund,
    remainingKurus: remaining,
    remainingSplit: UstanomiDomain.calculateEscrowSplitKurus(remaining),
    providerVerified: providerVerified && validRefund > 0,
  );
}

/// Guard for `078`: only the customer of a `CUSTOMER_APPROVED_RELEASED` job
/// may submit a review once.
bool canSubmitReview078(
  EscrowJob job, {
  required int? viewerUserId,
  required bool alreadyReviewed,
  int stars = 5,
}) {
  return viewerUserId != null &&
      viewerUserId > 0 &&
      viewerUserId == job.customerId &&
      job.masterId != viewerUserId &&
      job.escrowStatus == 'CUSTOMER_APPROVED_RELEASED' &&
      !alreadyReviewed &&
      stars >= 1 &&
      stars <= 5;
}

/// Guard for `079 → 080`: calculated net share becomes paid ONLY when
/// an explicit bank transfer record matches job code, pro id, and net amount
/// and neither dispute hold nor refund pending is active.
bool isBankPayoutMatched080(
  EscrowJob job,
  BankTransferMatch? match, {
  bool payoutHeldInReview = false,
}) {
  if (match == null || payoutHeldInReview || job.visit.refundPending) {
    return false;
  }
  final int expectedNet =
      UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus).proPayoutKurus;
  return match.status == BankPayoutMatchStatus.matched &&
      match.requestCode == job.requestCode &&
      match.payoutAmountKurus == expectedNet &&
      match.matchedProId == job.masterId &&
      job.escrowStatus == 'CUSTOMER_APPROVED_RELEASED' &&
      match.bankRecordCode.trim().isNotEmpty;
}

/// Isolated synthetic state payload across `075`–`080`.
/// Never calls `jobsRepositoryProvider`, `reviewsRepositoryProvider`,
/// `offersRepositoryProvider`, `apiClientProvider`, or live PayTR/payouts.
class SettlementPreviewArgs {
  const SettlementPreviewArgs({
    required this.job,
    this.disputeTopic = 'Eksik hizmet',
    this.disputeDescription = 'Bir kapak kapanmıyor.',
    this.disputeEvidenceCount = 1,
    this.disputeFileCode = 'DS-082',
    this.disputeTimestamp = 'Bugün 11.20',
    this.refundRequestedKurus = 50000,
    this.providerRefundVerified = true,
    this.payoutHeldInReview = false,
    this.reviewText = 'Zamanında geldi, temiz çalıştı.',
    this.alreadyReviewed = false,
    this.payoutAccountTail = '•• 42',
    this.bankMatch,
  });

  final EscrowJob job;
  final String disputeTopic;
  final String disputeDescription;
  final int disputeEvidenceCount;
  final String disputeFileCode;
  final String disputeTimestamp;
  final int refundRequestedKurus;
  final bool providerRefundVerified;
  final bool payoutHeldInReview;
  final String reviewText;
  final bool alreadyReviewed;
  final String payoutAccountTail;
  final BankTransferMatch? bankMatch;

  SettlementPreviewArgs copyWith({
    EscrowJob? job,
    String? disputeTopic,
    String? disputeDescription,
    int? disputeEvidenceCount,
    String? disputeFileCode,
    String? disputeTimestamp,
    int? refundRequestedKurus,
    bool? providerRefundVerified,
    bool? payoutHeldInReview,
    String? reviewText,
    bool? alreadyReviewed,
    String? payoutAccountTail,
    BankTransferMatch? bankMatch,
  }) =>
      SettlementPreviewArgs(
        job: job ?? this.job,
        disputeTopic: disputeTopic ?? this.disputeTopic,
        disputeDescription: disputeDescription ?? this.disputeDescription,
        disputeEvidenceCount: disputeEvidenceCount ?? this.disputeEvidenceCount,
        disputeFileCode: disputeFileCode ?? this.disputeFileCode,
        disputeTimestamp: disputeTimestamp ?? this.disputeTimestamp,
        refundRequestedKurus: refundRequestedKurus ?? this.refundRequestedKurus,
        providerRefundVerified:
            providerRefundVerified ?? this.providerRefundVerified,
        payoutHeldInReview: payoutHeldInReview ?? this.payoutHeldInReview,
        reviewText: reviewText ?? this.reviewText,
        alreadyReviewed: alreadyReviewed ?? this.alreadyReviewed,
        payoutAccountTail: payoutAccountTail ?? this.payoutAccountTail,
        bankMatch: bankMatch ?? this.bankMatch,
      );
}

SettlementPreviewArgs? _resolveSettlementArgs(
  WidgetRef ref,
  SettlementPreviewArgs? explicit, {
  String defaultStatus = 'WORK_IN_PROGRESS',
  bool payoutHeld = false,
  bool includeMatchedBank = true,
}) {
  if (explicit != null) return explicit;
  final bool localSample = ref.watch(localSampleMediaProvider);
  if (!localSample) return null;
  return SettlementPreviewArgs(
    payoutHeldInReview: payoutHeld,
    bankMatch: includeMatchedBank
        ? const BankTransferMatch(
            status: BankPayoutMatchStatus.matched,
            requestCode: 'US-2048',
            payoutAmountKurus: 220000,
            matchedProId: 2,
            bankRecordCode: 'BN-82',
          )
        : null,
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
      escrowStatus: defaultStatus,
      workDoneAt: DateTime(2026, 12, 27, 14, 0),
      paymentReference: 'US-2048',
      proName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
      customerName: 'Elif Kaya',
    ),
  );
}

String _formatTl075(int kurus) {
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

Widget? _settlementNavBar(BuildContext context) {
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

Widget _infoCardBox(
  UstanomiColors c, {
  required IconData icon,
  required String label,
  required String value,
}) {
  return Material(
    color: c.bgSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: c.borderSubtle),
    ),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Icon(icon, color: c.textMuted),
      title: Text(
        label,
        style: TextStyle(color: c.textMuted, fontSize: 12.5),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          value,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

/// 075: Uyuşmazlık merkezi — uyuşmazlık açılınca ilgili hakediş incelemeye alınır (`→ 076`).
class DisputePreview075Screen extends ConsumerWidget {
  const DisputePreview075Screen({
    super.key,
    this.args,
    this.onSubmitted,
  });

  final SettlementPreviewArgs? args;
  final ValueChanged<SettlementPreviewArgs>? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? data = _resolveSettlementArgs(
      ref,
      args,
      defaultStatus: 'WORK_IN_PROGRESS',
    );
    final int? viewerId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Uyuşmazlık merkezi',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.gavel_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Uyuşmazlık önizlemesi için geçerli iş seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool isPartyCustomer =
        viewerId != null && viewerId > 0 && viewerId == job.customerId;
    final bool canOpenDispute = isPartyCustomer &&
        (job.escrowStatus == 'FUNDS_HELD_IN_POOL' ||
            job.escrowStatus == 'WORK_IN_PROGRESS');

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Uyuşmazlık merkezi',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Uyuşmazlık açılınca ilgili hakediş incelemeye alınır.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                Text(
                  '${job.requestCode} · İçeriği yalnız yetkililer inceler.',
                  key: const Key('dispute-075-privacy-header'),
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _infoCardBox(
                  c,
                  icon: Icons.build_outlined,
                  label: 'Konu',
                  value: data.disputeTopic,
                ),
                const SizedBox(height: 10),
                _infoCardBox(
                  c,
                  icon: Icons.edit_outlined,
                  label: 'Açıklama',
                  value: data.disputeDescription,
                ),
                const SizedBox(height: 10),
                _infoCardBox(
                  c,
                  icon: Icons.photo_library_outlined,
                  label: 'Kanıt ekle',
                  value: '${data.disputeEvidenceCount} fotoğraf',
                ),
                const SizedBox(height: 10),
                _infoCardBox(
                  c,
                  icon: Icons.credit_card_outlined,
                  label: 'Talebim',
                  value:
                      'Kısmi iade · ${_formatTl075(data.refundRequestedKurus)}',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!canOpenDispute) ...<Widget>[
                  Text(
                    'İtirazı yalnız ilgili işin müşterisi açık ödeme/işlem aşamasında başlatabilir.',
                    key: const Key('dispute-075-guard-note'),
                    style: TextStyle(
                      color: c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('dispute-075-submit-cta'),
                    onPressed: canOpenDispute
                        ? () {
                            final SettlementPreviewArgs next = data.copyWith(
                              payoutHeldInReview: true,
                              job: job.withStatus('DISPUTED'),
                            );
                            if (onSubmitted != null) {
                              onSubmitted!(next);
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      DisputeTrackingPreview076Screen(
                                          args: next),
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
                    child: const Text('İtirazı ilet'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 076: İtiraz takibi — taraflar dosyayı ve talep edilen ek belgeleri izler (`→ 077`).
class DisputeTrackingPreview076Screen extends ConsumerWidget {
  const DisputeTrackingPreview076Screen({
    super.key,
    this.args,
    this.onDecisionPressed,
  });

  final SettlementPreviewArgs? args;
  final ValueChanged<SettlementPreviewArgs>? onDecisionPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? data = _resolveSettlementArgs(
      ref,
      args,
      defaultStatus: 'DISPUTED',
      payoutHeld: true,
    );

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('İtiraz takibi',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.gavel_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'İtiraz takibi için geçerli dosya bulunamadı.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool held =
        data.payoutHeldInReview || job.escrowStatus == 'DISPUTED';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'İtiraz takibi',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Taraflar dosyayı ve talep edilen ek belgeleri izleyebilir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.accentSecondary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'DURUM TAKİBİ',
                      style: TextStyle(
                        color: c.accentSecondary,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Dosya ${data.disputeFileCode} · ${_formatTl075(data.refundRequestedKurus)} talep',
                  key: const Key('dispute-076-file-header'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _Timeline076Row(
                  done: true,
                  active: false,
                  icon: Icons.check_rounded,
                  title: 'Başvuru alındı',
                  subtitle: data.disputeTimestamp,
                  showLineAfter: true,
                ),
                _Timeline076Row(
                  done: true,
                  active: false,
                  icon: Icons.check_rounded,
                  title: 'Belgeler kaydedildi',
                  subtitle: '${data.disputeEvidenceCount} fotoğraf',
                  showLineAfter: true,
                ),
                _Timeline076Row(
                  done: false,
                  active: true,
                  icon: Icons.access_time_rounded,
                  title: 'İnceleme sürüyor',
                  subtitle: held
                      ? 'İlgili aktarım bekliyor'
                      : 'Dosya inceleniyor',
                  showLineAfter: true,
                ),
                const _Timeline076Row(
                  done: false,
                  active: false,
                  icon: null,
                  title: 'Karar ve bildirim',
                  subtitle: '',
                  showLineAfter: true,
                ),
                ListTile(
                  key: const Key('dispute-076-support-row'),
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: c.bgElevated,
                    child: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 16,
                      color: c.amberText,
                    ),
                  ),
                  title: const Text(
                    'Destekle görüş',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: c.textMuted),
                  onTap: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Temsili önizleme: ${data.disputeFileCode} (${job.requestCode}) destek görüşmesi ağ çağrısı yapmaz.',
                      ),
                    ),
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
                key: const Key('dispute-076-decision-cta'),
                onPressed: () {
                  if (onDecisionPressed != null) {
                    onDecisionPressed!(data);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PartialRefund077Screen(args: data),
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
                child: const Text('Örnek kararı gör'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Timeline076Row extends StatelessWidget {
  const _Timeline076Row({
    required this.done,
    required this.active,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.showLineAfter,
  });

  final bool done;
  final bool active;
  final IconData? icon;
  final String title;
  final String subtitle;
  final bool showLineAfter;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final Color fill = done
        ? c.accentSecondary
        : (active ? c.cta.withValues(alpha: 0.14) : c.bgSurface);
    final Color border =
        done ? c.accentSecondary : (active ? c.amberText : c.borderSubtle);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 30,
            child: Column(
              children: <Widget>[
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: icon == null
                      ? null
                      : Icon(
                          icon,
                          size: 16,
                          color: done ? Colors.white : c.amberText,
                        ),
                ),
                if (showLineAfter)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: c.borderSubtle,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15.5),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(color: c.textMuted, fontSize: 13.5),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 077: Kısmi iade — iade sonucu ödeme sağlayıcısından doğrulanır; paylar kalan tutar üzerinden düzeltilir (`→ 068`).
class PartialRefund077Screen extends ConsumerWidget {
  const PartialRefund077Screen({
    super.key,
    this.args,
    this.onBackToJobs,
  });

  final SettlementPreviewArgs? args;
  final ValueChanged<EscrowJob>? onBackToJobs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? data = _resolveSettlementArgs(
      ref,
      args,
      defaultStatus: 'DISPUTED',
      payoutHeld: true,
    );

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Kısmi iade',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.currency_lira_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Kısmi iade kararı için geçerli kayıt bulunamadı.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final PartialRefundCalculation calc = calculatePartialRefund077(
      job.amountKurus,
      data.refundRequestedKurus,
      providerVerified: data.providerRefundVerified,
    );

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Kısmi iade',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'İade sonucu ödeme sağlayıcısından doğrulanır. Paylar kalan tutar üzerinden düzeltilir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    color: (calc.providerVerified
                            ? c.accentSecondary
                            : c.accentCoral)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'İade tutarı',
                        style: TextStyle(
                          color: calc.providerVerified
                              ? c.accentSecondary
                              : c.accentCoral,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        calc.providerVerified
                            ? _formatTl075(calc.confirmedRefundKurus)
                            : 'Sağlayıcı teyidi bekleniyor',
                        key: const Key('refund-077-amount'),
                        style: TextStyle(
                          color: calc.providerVerified
                              ? c.accentSecondary
                              : c.accentCoral,
                          fontSize: calc.providerVerified ? 28 : 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Örnek karar · ${data.disputeTopic}',
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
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
                      ListTile(
                        leading: Icon(Icons.credit_card_outlined,
                            color: c.textMuted),
                        title: const Text('İlk tahsilat',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          _formatTl075(calc.totalKurus),
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.arrow_back_rounded,
                            color: c.textMuted),
                        title: const Text('Doğrulanan iade',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          calc.providerVerified
                              ? _formatTl075(calc.confirmedRefundKurus)
                              : 'Sağlayıcı doğrulaması bekleniyor',
                          key: const Key('refund-077-verified-line'),
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text('Kalan hizmet bedeli',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          _formatTl075(calc.remainingKurus),
                          key: const Key('refund-077-remaining'),
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('refund-077-inspect-row'),
                        leading: Icon(Icons.chat_bubble_outline_rounded,
                            color: c.textMuted),
                        title: const Text('Kararı incele',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            key: const Key('refund-077-split-notice'),
                            content: Text(
                              'Kalan ${_formatTl075(calc.remainingKurus)} üzerinden pay: Usta ${_formatTl075(calc.remainingSplit.proPayoutKurus)}, Platform ${_formatTl075(calc.remainingSplit.platformFeeKurus)}.',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  calc.providerVerified
                      ? 'İade sonucu ödeme sağlayıcısından doğrulanır. Paylar kalan tutar üzerinden düzeltilir (Usta: ${_formatTl075(calc.remainingSplit.proPayoutKurus)}, Komisyon: ${_formatTl075(calc.remainingSplit.platformFeeKurus)}).'
                      : 'Ödeme sağlayıcısı iade teyidi olmadan kısmi iade kesinleşmez.',
                  key: const Key('refund-077-provider-guard'),
                  style: TextStyle(
                    color: calc.providerVerified ? c.textMuted : c.accentCoral,
                    fontSize: 12.5,
                    fontWeight: calc.providerVerified
                        ? FontWeight.w400
                        : FontWeight.w600,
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
                key: const Key('refund-077-back-cta'),
                onPressed: () {
                  if (onBackToJobs != null) {
                    onBackToJobs!(job);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => JobTracking068Screen(
                          jobId: job.id,
                          initialJob: job,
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
                child: const Text('İşlerime dön'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 078: Hizmeti değerlendir — yalnız tamamlanan işin müşterisi bir kez değerlendirme yapabilir (`→ 037`).
class RateService078Screen extends ConsumerStatefulWidget {
  const RateService078Screen({
    super.key,
    this.args,
    this.onSubmitted,
  });

  final SettlementPreviewArgs? args;
  final void Function(EscrowJob job, int stars, String comment)? onSubmitted;

  @override
  ConsumerState<RateService078Screen> createState() =>
      _RateService078ScreenState();
}

class _RateService078ScreenState extends ConsumerState<RateService078Screen> {
  int _stars = 5;
  bool _shareWorkOnly = true;
  bool _submitted = false;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? data = _resolveSettlementArgs(
      ref,
      widget.args,
      defaultStatus: 'CUSTOMER_APPROVED_RELEASED',
    );
    final int? viewerId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Hizmeti değerlendir',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.star_outline_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Değerlendirme için tamamlanan iş seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool alreadyReviewed = data.alreadyReviewed || _submitted;
    final bool canReview = canSubmitReview078(
      job,
      viewerUserId: viewerId,
      alreadyReviewed: alreadyReviewed,
      stars: _stars,
    );

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Hizmeti değerlendir',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Tamamlanan işin müşterisi yalnız bir değerlendirme yapabilir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 30,
                      backgroundImage: const AssetImage(_kProPhotoAsset),
                      backgroundColor: c.bgElevated,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          for (int i = 1; i <= 5; i++)
                            IconButton(
                              key: Key('rate-078-star-$i'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 44, minHeight: 44),
                              icon: Icon(
                                i <= _stars
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 32,
                                color: i <= _stars
                                    ? const Color(0xFFD68C19)
                                    : c.borderSubtle,
                              ),
                              onPressed: alreadyReviewed
                                  ? null
                                  : () => setState(() => _stars = i),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '${job.proName ?? 'Usta'} · ${job.title}',
                  key: const Key('rate-078-title'),
                  style: const TextStyle(
                    fontSize: 17,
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
                        leading:
                            Icon(Icons.edit_outlined, color: c.textMuted),
                        title: const Text('Yorumun',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          data.reviewText,
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('rate-078-consent-toggle'),
                        leading: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _shareWorkOnly
                                ? c.accentSecondary
                                : c.bgSurface,
                            border: Border.all(
                              color: _shareWorkOnly
                                  ? c.accentSecondary
                                  : c.borderSubtle,
                              width: 1.5,
                            ),
                          ),
                          child: _shareWorkOnly
                              ? const Icon(Icons.check_rounded,
                                  size: 16, color: Colors.white)
                              : null,
                        ),
                        title: const Text(
                          'Yalnızca iş deneyimimi paylaşıyorum',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        onTap: alreadyReviewed
                            ? null
                            : () => setState(
                                () => _shareWorkOnly = !_shareWorkOnly),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!canReview) ...<Widget>[
                  Text(
                    alreadyReviewed
                        ? 'Bu tamamlanan iş için değerlendirme zaten gönderildi (yalnız 1 hak).'
                        : 'Tamamlanan işin müşterisi yalnız bir değerlendirme yapabilir.',
                    key: const Key('rate-078-guard-note'),
                    style: TextStyle(
                      color: alreadyReviewed ? c.accentSecondary : c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('rate-078-submit-cta'),
                    onPressed: canReview
                        ? () {
                            setState(() => _submitted = true);
                            if (widget.onSubmitted != null) {
                              widget.onSubmitted!(
                                  job, _stars, data.reviewText);
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _SyntheticReview037Preview(
                                    proName: job.proName ?? 'Usta',
                                    jobTitle: job.title,
                                    stars: _stars,
                                    comment: data.reviewText,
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
                    child: const Text('Yorumu gönder'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolated `078 → 037` landing preview showing the customer's single synthetic review
/// without hitting `reviewsRepositoryProvider` or live server data.
class _SyntheticReview037Preview extends StatelessWidget {
  const _SyntheticReview037Preview({
    required this.proName,
    required this.jobTitle,
    required this.stars,
    required this.comment,
  });

  final String proName;
  final String jobTitle;
  final int stars;
  final String comment;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text('Değerlendirmeler',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Material(
            color: c.bgSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: c.borderSubtle),
            ),
            child: ListTile(
              key: const Key('review-037-synthetic-item'),
              leading: CircleAvatar(
                backgroundImage: const AssetImage(_kProPhotoAsset),
                backgroundColor: c.bgElevated,
              ),
              title: Text(
                '$proName · $jobTitle ($stars/5)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                comment,
                style: TextStyle(color: c.textMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 079: Hakedişlerim — 2.200 TL hesaplanan paydır; banka sonucu gelmeden ödendi sayılmaz (`→ 080`).
class ProPayouts079Screen extends ConsumerWidget {
  const ProPayouts079Screen({
    super.key,
    this.args,
    this.onMatchedTransition,
  });

  final SettlementPreviewArgs? args;
  final ValueChanged<SettlementPreviewArgs>? onMatchedTransition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? data = _resolveSettlementArgs(
      ref,
      args,
      defaultStatus: 'CUSTOMER_APPROVED_RELEASED',
      includeMatchedBank: true,
    );

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Hakedişlerim',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Hakediş önizlemesi için geçerli iş seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final EscrowSplitResult split =
        UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus);
    final bool matched = isBankPayoutMatched080(
      job,
      data.bankMatch,
      payoutHeldInReview: data.payoutHeldInReview,
    );

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Hakedişlerim',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(
                  '${_formatTl075(split.proPayoutKurus)} hesaplanan paydır. Banka sonucu henüz gelmemiştir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1710),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Teklif tutarı',
                        style: TextStyle(
                            color: Color(0xFFD5CFC4), fontSize: 13.5),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _formatTl075(split.totalKurus),
                        key: const Key('payout-079-gross'),
                        style: const TextStyle(
                          color: Color(0xFFF6B21C),
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          const Expanded(
                            child: Text(
                              'Platform komisyonu',
                              style: TextStyle(color: Color(0xFFD5CFC4)),
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.only(right: 16),
                            child: Text('%12',
                                style: TextStyle(color: Color(0xFF9C9486))),
                          ),
                          Text(
                            _formatTl075(split.platformFeeKurus),
                            key: const Key('payout-079-fee'),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          const Expanded(
                            child: Text(
                              'Tahmini usta payı',
                              style: TextStyle(color: Color(0xFFD5CFC4)),
                            ),
                          ),
                          Text(
                            _formatTl075(split.proPayoutKurus),
                            key: const Key('payout-079-net'),
                            style: const TextStyle(
                              color: Color(0xFFF6B21C),
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '${job.title} · ${job.requestCode}',
                  key: const Key('payout-079-job-code'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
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
                      ListTile(
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: c.accentSecondary,
                          child: const Icon(Icons.check_rounded,
                              size: 16, color: Colors.white),
                        ),
                        title: const Text('Müşteri onayladı',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.access_time_rounded,
                            color: c.textMuted),
                        title: const Text('Aktarım bekleniyor',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          'Ödeme hesabı ${data.payoutAccountTail}',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('payout-079-info-row'),
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text('Ödeme bilgileri',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Hesap ${data.payoutAccountTail} · Hesaplanan pay ${_formatTl075(split.proPayoutKurus)}.',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${_formatTl075(split.proPayoutKurus)} hesaplanan paydır. Banka sonucu henüz gelmemiştir.',
                  key: const Key('payout-079-pending-note'),
                  style: TextStyle(color: c.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!matched) ...<Widget>[
                  Text(
                    data.payoutHeldInReview || job.visit.refundPending
                        ? 'İtiraz veya iade incelemesi varken aktarım sonucu onaylanmaz.'
                        : 'Eşleşen banka aktarımı doğrulanmadan net pay kesinleşmez.',
                    key: const Key('payout-079-mismatch-guard'),
                    style: TextStyle(
                      color: c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('payout-079-result-cta'),
                    onPressed: matched
                        ? () {
                            if (onMatchedTransition != null) {
                              onMatchedTransition!(data);
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      PayoutCompleted080Screen(args: data),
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
                    child: const Text('Aktarım sonucunu gör'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 080: Ödeme tamamlandı — yalnızca banka sonucu eşleştiğinde (`isBankPayoutMatched080`) ödendi gösterilir (`→ 057`).
class PayoutCompleted080Screen extends ConsumerWidget {
  const PayoutCompleted080Screen({
    super.key,
    this.args,
    this.previewPendingDemo = false,
    this.onReturnPanel,
  });

  final SettlementPreviewArgs? args;
  final bool previewPendingDemo;
  final VoidCallback? onReturnPanel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final SettlementPreviewArgs? resolved = _resolveSettlementArgs(
      ref,
      args,
      defaultStatus: 'CUSTOMER_APPROVED_RELEASED',
      includeMatchedBank: !previewPendingDemo,
    );
    final GoRouter? router = GoRouter.maybeOf(context);

    if (resolved == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Aktarım durumu',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.info_outline_rounded,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Banka aktarım durumu için kayıt seçilmedi.',
          ),
        ),
      );
    }

    final SettlementPreviewArgs data = args == null && previewPendingDemo
        ? resolved.copyWith(
            bankMatch: const BankTransferMatch(
              status: BankPayoutMatchStatus.pending,
              requestCode: 'US-2048',
              payoutAmountKurus: 220000,
              matchedProId: 2,
              bankRecordCode: '',
            ),
          )
        : resolved;
    final EscrowJob job = data.job;
    final bool matched = isBankPayoutMatched080(
      job,
      data.bankMatch,
      payoutHeldInReview: data.payoutHeldInReview,
    );
    final int netKurus =
        UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus).proPayoutKurus;

    if (!matched) {
      final bool blockedByHold =
          data.payoutHeldInReview || job.visit.refundPending;
      final bool pendingBank = data.bankMatch == null ||
          data.bankMatch!.status == BankPayoutMatchStatus.pending;
      final String appBarTitle =
          blockedByHold || pendingBank ? 'Aktarım beklemede' : 'Aktarım eşleşmedi';
      final String emptyTitle = blockedByHold
          ? 'Aktarım incelemede veya iade sürecinde.'
          : (pendingBank
              ? 'Banka sonucu henüz netleşmedi.'
              : 'Banka sonucu eşleşmedi.');
      final String emptyMessage = blockedByHold
          ? 'İtiraz incelemesi veya iade talebi sürerken aktarım onayı verilmez.'
          : (pendingBank
              ? 'Banka eşleşmesi gelmeden tutar aktarımı kesinleşmez.'
              : 'İş kaydı, tutar veya hesap eşleşmediği için aktarım onaylanmadı.');

      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: Text(appBarTitle,
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        bottomNavigationBar: _settlementNavBar(context),
        body: Center(
          child: EmptyState(
            key: const Key('payout-080-unmatched-view'),
            icon: blockedByHold
                ? Icons.pause_circle_outline_rounded
                : (pendingBank
                    ? Icons.schedule_rounded
                    : Icons.info_outline_rounded),
            title: emptyTitle,
            message: emptyMessage,
          ),
        ),
      );
    }

    final BankTransferMatch bank = data.bankMatch!;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Ödeme tamamlandı',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Banka sonucu eşleştiğinde tutar ödendi olarak işaretlenir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settlementNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              children: <Widget>[
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: c.accentSecondary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      color: c.accentSecondary,
                      size: 34,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '${job.title} · ${job.requestCode}',
                  key: const Key('payout-080-job-code'),
                  style: const TextStyle(
                    fontSize: 17,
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
                        leading: Icon(Icons.credit_card_outlined,
                            color: c.textMuted),
                        title: const Text('Usta payı',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          _formatTl075(netKurus),
                          key: const Key('payout-080-net'),
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('payout-080-verified-row'),
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: c.accentSecondary,
                          child: const Icon(Icons.check_rounded,
                              size: 16, color: Colors.white),
                        ),
                        title: const Text('Banka sonucu doğrulandı',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          'Örnek kayıt ${bank.bankRecordCode}',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('payout-080-history-row'),
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text('İşlem geçmişi',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Örnek kayıt ${bank.bankRecordCode}: ${_formatTl075(netKurus)} ödendi.',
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
                key: const Key('payout-080-panel-cta'),
                onPressed: () {
                  if (onReturnPanel != null) {
                    onReturnPanel!();
                  } else if (router != null) {
                    router.go('/requests?tab=2');
                  } else {
                    Navigator.of(context).maybePop();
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
                child: const Text('Panelime dön'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
