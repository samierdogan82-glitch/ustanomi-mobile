import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../messages/inbox_screen.dart' show kInboxPath;
import '../reviews/review_models.dart';
import '../reviews/review_sheet.dart';
import '../reviews/reviews_repository.dart';
import 'dispute_screen.dart';
import 'job_models.dart';
import 'jobs_repository.dart';
import 'receipt.dart';
import 'service_support.dart';
import 'visit_controls.dart';

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Standalone "İşlerim" page (customers reach it from Talepler).
class JobsScreen extends StatelessWidget {
  const JobsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('İşlerim'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: const JobsList(),
    );
  }
}

/// Escrow jobs with the actions the viewer's role allows. Also embedded in
/// the pro panel's "İşlerim" tab.
class JobsList extends ConsumerWidget {
  const JobsList({super.key, this.proOnly = false});

  /// When true (Usta paneli · İşlerim), show only jobs assigned to this pro
  /// and exclude jobs the pro opened as a customer.
  final bool proOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isPro =
        ref.watch(authControllerProvider.select((AuthState s) => s.isPro));
    final int? myId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final AsyncValue<List<EscrowJob>> jobs = ref.watch(jobsProvider);
    return jobs.when(
      loading: () => const SkeletonList(),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(userMessage(e),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
          TextButton(
              onPressed: ref.read(jobsProvider.notifier).refresh,
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (List<EscrowJob> rawList) {
        final List<EscrowJob> list = proOnly && myId != null
            ? rawList
                .where((EscrowJob j) =>
                    j.customerId != myId &&
                    (j.masterId == null || j.masterId == myId))
                .toList(growable: false)
            : rawList;
        return RefreshIndicator(
          onRefresh: ref.read(jobsProvider.notifier).refresh,
          child: list.isEmpty
              ? ListView(children: const <Widget>[
                  EmptyState(
                    icon: Icons.verified_user_outlined,
                    title: 'Henüz iş yok.',
                    message:
                        'Bir teklifi kabul edip ödediğinde iş burada görünür. Ödemen iş onaylanana kadar PayTR\'de bekler.',
                  ),
                ])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int i) =>
                      EntranceAnimation(
                          index: i,
                          // What I am on this job decides the buttons: a pro who
                          // ordered it as a customer approves it as the customer.
                          key: ValueKey<int>(list[i].id),
                          child: _JobCard(
                              job: list[i],
                              isPro: isPro && list[i].customerId != myId)),
                ),
        );
      },
    );
  }
}

class _JobCard extends ConsumerStatefulWidget {
  const _JobCard({required this.job, required this.isPro});
  final EscrowJob job;
  final bool isPro;

  @override
  ConsumerState<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends ConsumerState<_JobCard> {
  EscrowJob get job => widget.job;
  bool get isPro => widget.isPro;

  /// A money action is running: the buttons stay down until it answers, so
  /// a double tap cannot send the same transition twice.
  bool _busy = false;

  Future<void> _changeVisit(VisitAction action, DateTime? date) async {
    if (_busy) return;
    setState(() => _busy = true);
    final JobsController controller = ref.read(jobsProvider.notifier);
    try {
      await ref
          .read(jobsRepositoryProvider)
          .changeVisit(job, action, isPro: isPro, date: date);
      await controller.refresh();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      if (e.statusCode == 409) await controller.refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(
      BuildContext context, WidgetRef ref, JobAction action) async {
    if (_busy) return;
    if (action == JobAction.dispute) {
      // Reason, description and photos live in the dispute center.
      openDisputeScreen(context, job.id);
      return;
    }
    bool ok = true;
    if (action == JobAction.approve) {
      ok = await _confirmRelease(context, job);
    }
    if (!ok || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    setState(() => _busy = true);
    try {
      await ref.read(jobsProvider.notifier).apply(job, action);
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(SnackBar(
          content: Text(switch (action) {
        JobAction.start => 'İş başlatıldı.',
        JobAction.markDone =>
          'Müşteriye bildirildi. ${job.reviewAfterDays} gün yanıt gelmezse teslim incelemeye alınır.',
        // Released, not paid: the transfer goes out with the next payout batch.
        JobAction.approve =>
          'Ödeme onaylandı. ${_tl(UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus).proPayoutKurus)} uzmanın hak edişine eklendi; banka transferiyle ödenecek.',
        JobAction.dispute => 'İtiraz açıldı.',
      })));
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
      if (mounted && e.statusCode == 409) {
        await ref.read(jobsProvider.notifier).refresh();
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // The money is with the pro: ask for a rating (skippable).
    if (action == JobAction.approve && context.mounted) {
      await _review(context, ref);
    }
  }

  /// Edit (prefilled sheet) or delete an existing review.
  Future<void> _manageReview(
      BuildContext context, WidgetRef ref, JobReview review) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Değerlendirmeyi düzenle'),
              subtitle: const Text('30 gün içinde değiştirilebilir'),
              onTap: () => Navigator.of(sheet).pop('edit')),
          ListTile(
              leading:
                  Icon(Icons.delete_outline, color: context.colors.accentCoral),
              title: Text('Değerlendirmeyi sil',
                  style: TextStyle(color: context.colors.accentCoral)),
              onTap: () => Navigator.of(sheet).pop('delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      if (choice == 'edit') {
        final ReviewDraft? draft = await showReviewSheet(context,
            jobTitle: job.title,
            initial: ReviewDraft(stars: review.stars, comment: review.comment));
        if (draft == null) return;
        await ref.read(myReviewsProvider.notifier).edit(review, draft);
        messenger.showSnackBar(
            const SnackBar(content: Text('Değerlendirmen güncellendi.')));
      } else {
        await ref.read(myReviewsProvider.notifier).remove(review);
        messenger.showSnackBar(
            const SnackBar(content: Text('Değerlendirmen silindi.')));
      }
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    }
  }

  /// Opens the review sheet on the root navigator and stores the draft.
  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final ReviewDraft? draft =
        await showReviewSheet(context, jobTitle: job.title);
    if (draft == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      await ref
          .read(myReviewsProvider.notifier)
          .submit(jobId: job.id, proUserId: job.masterId ?? 0, draft: draft);
      HapticFeedback.lightImpact();
      // The "money transferred" toast may still be up; replace it.
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(
          content: Text('Teşekkürler, değerlendirmen kaydedildi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool held = job.escrowStatus == 'FUNDS_HELD_IN_POOL';
    final List<JobAction> actions =
        held && (job.visit.refundPending || (isPro && job.visit.blocked))
            ? const <JobAction>[]
            : jobActionsFor(job.escrowStatus,
                isPro: isPro, workDone: job.workDoneAt != null);
    final JobReview? myReview = isPro
        ? null
        : ref.watch(myReviewsProvider
            .select((AsyncValue<Map<int, JobReview>> s) => s.value?[job.id]));
    // Released or refunded: either way the customer went through the job.
    final bool canReview = !isPro &&
        myReview == null &&
        (job.escrowStatus == 'CUSTOMER_APPROVED_RELEASED' ||
            job.escrowStatus == 'REFUNDED') &&
        ref.watch(myReviewsProvider).hasValue;
    final StatusTone tone = switch (job.escrowStatus) {
      'CUSTOMER_APPROVED_RELEASED' => StatusTone.success,
      'DISPUTED' || 'REFUNDED' || 'PAYMENT_FAILED' => StatusTone.danger,
      'FUNDS_HELD_IN_POOL' => StatusTone.info,
      _ => StatusTone.progress,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(children: <Widget>[
                Expanded(
                  child: Text(job.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                ),
                const SizedBox(width: 8),
                StatusChip(job.statusLabel,
                    tone: tone,
                    icon: job.escrowStatus == 'FUNDS_HELD_IN_POOL'
                        ? Icons.lock_outline_rounded
                        : null),
              ]),
              const SizedBox(height: 10),
              _Party(job: job, isPro: isPro),
              if (job.visit.at != null)
                Text(
                    "${job.visitKind == 'SURVEY' ? 'Keşif' : 'İş başlangıcı'} · ${job.serviceLocation == 'WORKSHOP' ? 'Usta atölyesi' : 'Müşteri adresi'}"),
              if (job.privateAddress != null &&
                  !job.visit.refundPending &&
                  (held || job.escrowStatus == 'WORK_IN_PROGRESS'))
                ExpansionTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(job.serviceLocation == 'WORKSHOP'
                      ? 'Atölye adresi · ${job.city}'
                      : 'Hizmet adresi · ${job.district} / ${job.city}'),
                  children: <Widget>[Text(job.privateAddress!)],
                ),
              const SizedBox(height: 12),
              Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(_tl(job.amountKurus),
                        style:
                            UstanomiTokens.tabularMono.copyWith(fontSize: 22)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${job.category} · ${job.city}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.colors.textMuted, fontSize: 12.5)),
                    ),
                  ]),
              const SizedBox(height: 14),
              if (!held || !job.visit.refundPending) _JobTimeline(job: job),
              if (held)
                VisitControls(
                    job: job,
                    isPro: isPro,
                    busy: _busy,
                    onAction: _changeVisit),
              if (job.visit.acceptedAt != null)
                ExpansionTile(
                  title: const Text('Erken başlama onayı'),
                  subtitle: Text(
                      '${_date(job.visit.acceptedAt!)} · ${job.visit.earlyVersion}'),
                  children: <Widget>[Text(job.visit.earlyText ?? '')],
                ),
              const SizedBox(height: 4),
              if (job.escrowStatus == 'WORK_IN_PROGRESS' &&
                  job.reviewDueAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      isPro
                          ? 'Teslimi bildirdin. Müşteri yanıt vermezse '
                              '${_date(job.reviewDueAt!)} tarihinde inceleme başlar. Ödeme bekler.'
                          : 'Teslimi onayla veya sorun bildir. ${_date(job.reviewDueAt!)} '
                              'tarihine kadar yanıt vermezsen inceleme başlar. Ödeme bekler.',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textMuted)),
                ),
              if (job.escrowStatus == 'DISPUTED')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => openDisputeScreen(context, job.id),
                      icon: const Icon(Icons.gavel_rounded, size: 18),
                      label: const Text('İtiraz detayı'),
                    ),
                  ),
                ),
              if (myReview != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: Icon(Icons.star_rounded,
                          size: 18, color: context.colors.accentAmber),
                      label: Text('Değerlendirmen · ${myReview.stars}/5'),
                      tooltip: 'Düzenle veya sil',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _manageReview(context, ref, myReview),
                    ),
                  ),
                ),
              if (canReview)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _review(context, ref),
                      icon: const Icon(Icons.star_outline_rounded, size: 18),
                      label: const Text('Uzmanı değerlendir'),
                    ),
                  ),
                ),
              if (job.paymentReference != null || _otherId(job, isPro) != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 4, children: <Widget>[
                    if (job.paymentReference != null &&
                        ref.watch(jobsRepositoryProvider)
                            is! DemoJobsRepository)
                      TextButton.icon(
                        key: Key('support-${job.id}'),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (BuildContext context) => ServiceSupport(
                            jobId: job.id,
                            api: ref.read(apiClientProvider),
                          ),
                        ),
                        icon: const Icon(Icons.support_agent, size: 18),
                        label: const Text('Destek'),
                      ),
                    if (job.paymentReference != null)
                      TextButton.icon(
                        key: Key('receipt-${job.id}'),
                        onPressed: () => showReceiptSheet(
                            context,
                            () => ref
                                .read(jobsRepositoryProvider)
                                .receipt(job.id)),
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('Makbuz'),
                      ),
                    if (_otherId(job, isPro) != null)
                      TextButton.icon(
                        onPressed: () => context
                            .push('/messages/new/${_otherId(job, isPro)}'),
                        icon: const Icon(Icons.chat_bubble_outline_rounded,
                            size: 18),
                        label: Text(isPro ? 'Müşteriye yaz' : 'Uzmana yaz'),
                      ),
                    TextButton.icon(
                      key: Key('job-track-${job.id}'),
                      onPressed: () {
                        final GoRouter? router = GoRouter.maybeOf(context);
                        if (router != null) {
                          router.push('/jobs/${job.id}', extra: job);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => JobTracking068Screen(
                                jobId: job.id,
                                initialJob: job,
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.timeline_rounded, size: 18),
                      label: const Text('Durum takibi'),
                    ),
                  ]),
                ),
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                // One wide main step; disputing sits beside it, quieter.
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final JobAction a in actions
                        .where((JobAction x) => x != JobAction.dispute))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton(
                            onPressed:
                                _busy ? null : () => _run(context, ref, a),
                            child: _busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : Text(a.label)),
                      ),
                    if (actions.contains(JobAction.dispute))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(context, ref, JobAction.dispute),
                          icon: const Icon(Icons.report_gmailerrorred_rounded,
                              size: 18),
                          label: Text(JobAction.dispute.label),
                        ),
                      ),
                  ],
                ),
              ],
            ]),
      ),
    );
  }
}

/// The other party's user id for "write" (null when unknown).
int? _otherId(EscrowJob job, bool isPro) {
  final int? id = isPro ? job.customerId : job.masterId;
  return id != null && id > 0 ? id : null;
}

/// Who is on the other side: the pro for a customer, the customer for a pro.
class _Party extends StatelessWidget {
  const _Party({required this.job, required this.isPro});
  final EscrowJob job;
  final bool isPro;

  @override
  Widget build(BuildContext context) {
    final String name = (isPro ? job.customerName : job.proName) ??
        (isPro ? 'Müşteri' : 'Uzman');
    final String initial =
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return Row(children: <Widget>[
      CircleAvatar(
        radius: 16,
        backgroundColor: context.colors.accentAmber.withValues(alpha: 0.18),
        child: Text(initial,
            style: TextStyle(
                fontWeight: FontWeight.w800, color: context.colors.amberText)),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text.rich(
          TextSpan(children: <InlineSpan>[
            TextSpan(
                text: isPro ? 'Müşteri  ' : 'Uzman  ',
                style: TextStyle(color: context.colors.textMuted)),
            TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            if (!isPro && job.proHandle != null)
              TextSpan(
                  text: '  @${job.proHandle}',
                  style: TextStyle(color: context.colors.textMuted)),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13.5),
        ),
      ),
    ]);
  }
}

/// Ödendi → Başladı → Bitti → Onaylandı, with a stop on dispute / refund.
class _JobTimeline extends StatelessWidget {
  const _JobTimeline({required this.job});
  final EscrowJob job;

  static const List<String> _steps = <String>[
    'Ödendi',
    'Başladı',
    'Bitti',
    'Onaylandı'
  ];

  /// Index of the last completed step; -1 before payment.
  int get _reached => switch (job.escrowStatus) {
        'PENDING_PAYMENT' || 'PAYMENT_FAILED' => -1,
        'FUNDS_HELD_IN_POOL' => 0,
        'WORK_IN_PROGRESS' => job.workDoneAt != null ? 2 : 1,
        'CUSTOMER_APPROVED_RELEASED' => 3,
        _ => job.workDoneAt != null ? 2 : 1, // DISPUTED / REFUNDED stop here
      };

  @override
  Widget build(BuildContext context) {
    final int reached = _reached;
    final bool halted =
        job.escrowStatus == 'DISPUTED' || job.escrowStatus == 'REFUNDED';
    final Color done = halted
        ? context.colors.accentCoral
        : (job.escrowStatus == 'CUSTOMER_APPROVED_RELEASED'
            ? context.colors.accentSecondary
            : context.colors.accentAmber);
    return Semantics(
      label: reached < 0
          ? 'Ödeme bekleniyor'
          : 'Aşama: ${_steps[reached]}${halted ? ', durduruldu' : ''}',
      excludeSemantics: true,
      child: Row(children: <Widget>[
        for (int i = 0; i < _steps.length; i++) ...<Widget>[
          if (i > 0)
            Expanded(
              child: Container(
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 16),
                  color: i <= reached ? done : context.colors.borderSubtle),
            ),
          Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i <= reached ? done : context.colors.bgElevated,
                border: Border.all(
                    color: i <= reached ? done : context.colors.borderSubtle),
              ),
              child: i <= reached
                  ? Icon(
                      halted && i == reached
                          ? Icons.pause_rounded
                          : Icons.check_rounded,
                      size: 14,
                      color: context.colors.onAccent)
                  : null,
            ),
            const SizedBox(height: 4),
            Text(_steps[i],
                style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        i == reached ? FontWeight.w800 : FontWeight.w500,
                    color: i <= reached
                        ? context.colors.textPrimary
                        : context.colors.textMuted)),
          ]),
        ],
      ]),
    );
  }
}

Future<bool> _confirmRelease(BuildContext context, EscrowJob job) async {
  final EscrowSplitResult s =
      UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus);
  final bool? ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    builder: (BuildContext ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Ödemeyi serbest bırak',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text('${job.title} işini onaylıyorsunuz. Bu işlem geri alınamaz.',
                style: TextStyle(color: context.colors.textMuted)),
            const SizedBox(height: 12),
            _row(context, 'Toplam', _tl(s.totalKurus)),
            _row(context, 'Uzmana (%88)', _tl(s.proPayoutKurus)),
            _row(context, 'Platform (%12)', _tl(s.platformFeeKurus)),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Onayla ve öde')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Vazgeç')),
          ]),
    ),
  );
  return ok ?? false;
}

Widget _row(BuildContext context, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: <Widget>[
        Expanded(
            child:
                Text(label, style: TextStyle(color: context.colors.textMuted))),
        Text(value, style: UstanomiTokens.tabularMono),
      ]),
    );

String _compactJobTl(int kurus) {
  if (kurus % 100 == 0) {
    final String whole = '${kurus ~/ 100}';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write('.');
      out.write(whole[i]);
    }
    return '$out TL';
  }
  return _tl(kurus);
}

enum Job069ActionKind {
  visitInfo,
  inspectDelivery,
  receipt,
  cancelRefund,
  reportIssue,
  disputeTrack,
  support,
}

class Job069ActionItem {
  const Job069ActionItem({
    required this.kind,
    required this.label,
    required this.icon,
    this.danger = false,
  });

  final Job069ActionKind kind;
  final String label;
  final IconData icon;
  final bool danger;
}

/// Computes `069 İşlemler` actions strictly from the job's current lifecycle state and viewer role.
List<Job069ActionItem> job069ActionsFor(
  EscrowJob job, {
  required bool isPro,
}) {
  final List<Job069ActionItem> out = <Job069ActionItem>[
    const Job069ActionItem(
      kind: Job069ActionKind.visitInfo,
      label: 'Randevu bilgisi',
      icon: Icons.access_time_rounded,
    ),
  ];

  final bool held = job.escrowStatus == 'FUNDS_HELD_IN_POOL';
  final bool inProgress = job.escrowStatus == 'WORK_IN_PROGRESS';
  final bool disputed = job.escrowStatus == 'DISPUTED';

  if (!isPro && inProgress && job.workDoneAt != null) {
    out.add(const Job069ActionItem(
      kind: Job069ActionKind.inspectDelivery,
      label: 'Teslimi incele',
      icon: Icons.description_outlined,
    ));
  }
  if (job.paymentReference != null && job.paymentReference!.isNotEmpty) {
    out.add(const Job069ActionItem(
      kind: Job069ActionKind.receipt,
      label: 'İşlem belgesi',
      icon: Icons.credit_card_outlined,
    ));
  }
  if (!isPro && held && !job.visit.refundPending) {
    out.add(const Job069ActionItem(
      kind: Job069ActionKind.cancelRefund,
      label: 'İşi iptal et',
      icon: Icons.cancel_outlined,
      danger: true,
    ));
  }
  if (!isPro &&
      ((held && !job.visit.refundPending) || inProgress)) {
    out.add(const Job069ActionItem(
      kind: Job069ActionKind.reportIssue,
      label: 'Sorun bildir',
      icon: Icons.outlined_flag_rounded,
      danger: true,
    ));
  }
  if (disputed) {
    out.add(const Job069ActionItem(
      kind: Job069ActionKind.disputeTrack,
      label: 'İtiraz takibi',
      icon: Icons.gavel_rounded,
      danger: true,
    ));
  }
  out.add(const Job069ActionItem(
    kind: Job069ActionKind.support,
    label: 'Destek',
    icon: Icons.chat_bubble_outline_rounded,
  ));
  return out;
}

/// 069: İşlemler bottom sheet (`068 ↔ 069`).
Future<void> showJobActions069Sheet(
  BuildContext context,
  WidgetRef ref,
  EscrowJob job, {
  required bool isPro,
  bool syntheticPreview = false,
}) async {
  final List<Job069ActionItem> actions = job069ActionsFor(job, isPro: isPro);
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
      final double minSheetH = (vh * 0.74).clamp(320.0, vh * 0.86);
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: minSheetH,
            maxHeight: vh * 0.88,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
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
                          'İşlemler',
                          style: TextStyle(
                              fontSize: 23, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${job.requestCode} · ${job.title}',
                          style: TextStyle(color: c.textMuted, fontSize: 14),
                        ),
                        const SizedBox(height: 20),
                        for (int i = 0; i < actions.length; i++) ...<Widget>[
                          if (i > 0) Divider(height: 1, color: c.borderSubtle),
                          ListTile(
                            key: Key('job-069-action-${actions[i].kind.name}'),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 6),
                            leading: Icon(
                              actions[i].icon,
                              color: actions[i].danger
                                  ? c.accentCoral
                                  : c.amberText,
                            ),
                            title: Text(
                              actions[i].label,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: actions[i].danger
                                    ? c.accentCoral
                                    : c.textPrimary,
                              ),
                            ),
                            trailing: Icon(Icons.chevron_right_rounded,
                                color: c.textMuted),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              if (syntheticPreview) {
                                _handleSyntheticJob069Action(
                                    context, job, actions[i]);
                              } else {
                                _handleJob069Action(
                                    context, ref, job, actions[i].kind,
                                    isPro: isPro);
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('job-069-back-cta'),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  child: const Text('İşime dön'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

void _handleSyntheticJob069Action(
  BuildContext context,
  EscrowJob job,
  Job069ActionItem action,
) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      key: Key('job-069-synthetic-notice-${action.kind.name}'),
      content: Text(
        'Temsili önizleme: "${action.label}" eylemi gerçek iş, ağ veya ödeme işlemi başlatmaz (${job.requestCode}).',
      ),
    ),
  );
}

Future<void> _handleJob069Action(
  BuildContext context,
  WidgetRef ref,
  EscrowJob job,
  Job069ActionKind kind, {
  required bool isPro,
}) async {
  switch (kind) {
    case Job069ActionKind.visitInfo:
      final String place = job.serviceLocation == 'WORKSHOP'
          ? 'Usta atölyesi · ${job.city}'
          : (job.district.isEmpty ? job.city : '${job.district}, ${job.city}');
      final String when = job.visit.at != null
          ? '${_date(job.visit.at!)} · ${job.visitKind == 'SURVEY' ? 'Keşif' : 'İş başlangıcı'}'
          : (job.visitKind == 'SURVEY' ? 'Keşif randevusu' : 'İş başlangıcı');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('$when · $place')),
      );
    case Job069ActionKind.inspectDelivery:
      final bool ok = await _confirmRelease(context, job);
      if (!ok || !context.mounted) return;
      try {
        await ref.read(jobsProvider.notifier).apply(job, JobAction.approve);
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
                content: Text('Teslim onaylandı; ödeme serbest bırakıldı.')),
          );
        }
      } on ApiException catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    case Job069ActionKind.receipt:
      await showReceiptSheet(
        context,
        () => ref.read(jobsRepositoryProvider).receipt(job.id),
      );
    case Job069ActionKind.cancelRefund:
      try {
        await ref
            .read(jobsRepositoryProvider)
            .changeVisit(job, VisitAction.cancel, isPro: isPro);
        await ref.read(jobsProvider.notifier).refresh();
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('İade talebi kaydedildi.')),
          );
        }
      } on ApiException catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    case Job069ActionKind.reportIssue:
    case Job069ActionKind.disputeTrack:
      openDisputeScreen(context, job.id);
    case Job069ActionKind.support:
      if (ref.read(jobsRepositoryProvider) is! DemoJobsRepository) {
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (BuildContext ctx) =>
              ServiceSupport(jobId: job.id, api: ref.read(apiClientProvider)),
        );
      } else {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              '${job.requestCode} için destek kaydı açılabilir.',
            ),
          ),
        );
      }
  }
}

/// 068: İşlerim — single job status timeline (`DURUM TAKİBİ`), next action & responsible party, and `İşlemler → 069`.
class JobTracking068Screen extends ConsumerWidget {
  const JobTracking068Screen({
    super.key,
    required this.jobId,
    this.initialJob,
    this.isSyntheticPreview = false,
  });

  final int jobId;
  final EscrowJob? initialJob;
  final bool isSyntheticPreview;

  bool _isSyntheticMode(bool localSample) =>
      isSyntheticPreview ||
      (localSample &&
          initialJob == null &&
          (jobId == 2048 || jobId == 2049));

  EscrowJob? _syntheticPreviewJob(int id, bool localSample) {
    if (!localSample) return null;
    if (id == 2048) {
      return const EscrowJob(
        id: 2048,
        requestCode: 'US-2048',
        customerId: 1,
        masterId: 101,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Dolap montajı',
        description: 'Üç kapak montajı.',
        amountKurus: 250000,
        escrowStatus: 'FUNDS_HELD_IN_POOL',
        paymentReference: 'US-2048',
        proName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
      );
    }
    if (id == 2049) {
      return EscrowJob(
        id: 2049,
        requestCode: 'US-2048',
        customerId: 1,
        masterId: 101,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Dolap montajı',
        description: 'Üç kapak montajı tamamlandı.',
        amountKurus: 250000,
        escrowStatus: 'WORK_IN_PROGRESS',
        workDoneAt: DateTime(2026, 12, 27, 14, 0),
        paymentReference: 'US-2048',
        proName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
      );
    }
    return null;
  }

  EscrowJob? _resolveJob(WidgetRef ref, bool localSample) {
    if (jobId <= 0) return null;
    final EscrowJob? matchingInitial =
        initialJob != null && initialJob!.id == jobId ? initialJob : null;

    if (_isSyntheticMode(localSample)) {
      if (initialJob != null && matchingInitial == null) return null;
      return matchingInitial ?? _syntheticPreviewJob(jobId, localSample);
    }

    final List<EscrowJob>? live = ref.watch(jobsProvider).value;
    if (live != null) {
      for (final EscrowJob j in live) {
        if (j.id == jobId) return j;
      }
    }
    return matchingInitial;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool syntheticMode = _isSyntheticMode(localSample);
    final bool isPro =
        ref.watch(authControllerProvider.select((AuthState s) => s.isPro));
    final int? myId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final EscrowJob? job = _resolveJob(ref, localSample);
    final GoRouter? router = GoRouter.maybeOf(context);

    if (job == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('İşlerim',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.verified_user_outlined,
            title: 'İş kaydı bulunamadı.',
            message: 'Güncel iş durumunu görmek için işler listesini yenileyin.',
          ),
        ),
      );
    }

    final bool viewerIsPro = isPro && job.customerId != myId;
    final bool held = job.escrowStatus == 'FUNDS_HELD_IN_POOL';
    final bool inProgress = job.escrowStatus == 'WORK_IN_PROGRESS';
    final bool released = job.escrowStatus == 'CUSTOMER_APPROVED_RELEASED';
    final bool halted =
        job.escrowStatus == 'DISPUTED' || job.escrowStatus == 'REFUNDED';

    final String badgeLabel = released
        ? 'TAMAMLANDI'
        : (halted ? 'DURDURULDU' : 'DURUM TAKİBİ');
    final String scheduleSub =
        syntheticMode &&
                (job.id == 2048 || job.id == 2049) &&
                job.visit.at == null
            ? 'Yarın 10.00 · ${job.proName ?? 'Usta'}'
            : (job.visit.at != null
                ? '${_date(job.visit.at!)} · ${job.proName ?? 'Usta'}'
                : (job.proName ?? 'Randevu planlandı'));
    final String progressSub = held
        ? (job.visit.refundPending
            ? 'İade talebi inceleniyor'
            : 'Ustanın başlaması bekleniyor')
        : (inProgress
            ? (job.workDoneAt != null
                ? 'Usta teslimi bildirdi'
                : 'Usta işi yürütüyor · İşi tamamla bekleniyor')
            : (released ? 'İş tamamlandı' : 'İşlem durduruldu'));
    final String deliverySub = inProgress && job.workDoneAt != null
        ? 'Müşteri teslim onayı bekleniyor'
        : (released
            ? 'Ödeme serbest bırakıldı'
            : (job.escrowStatus == 'DISPUTED'
                ? 'İtiraz incelemesi sürüyor'
                : (job.escrowStatus == 'REFUNDED' ? 'İade edildi' : '')));

    final int? other = _otherId(job, viewerIsPro);
    final int reached = released
        ? 4
        : (inProgress && job.workDoneAt != null
            ? 3
            : (inProgress ? 2 : 1));

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'İşlerim',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('job-068-more-actions'),
            tooltip: 'İşlemler',
            icon: Icon(Icons.more_horiz_rounded, color: c.textPrimary),
            onPressed: () => showJobActions069Sheet(
              context,
              ref,
              job,
              isPro: viewerIsPro,
              syntheticPreview: syntheticMode,
            ),
          ),
        ],
      ),
      bottomNavigationBar: router == null
          ? null
          : FloatingNavBar(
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
            ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    key: const Key('job-068-status-badge'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: (halted ? c.accentCoral : c.accentSecondary)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      badgeLabel,
                      style: TextStyle(
                        color: halted ? c.accentCoral : c.accentSecondary,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${job.title} · ${job.requestCode}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                _Timeline068Step(
                  done: true,
                  active: false,
                  icon: Icons.check_rounded,
                  title: 'Ödeme doğrulandı',
                  subtitle: _compactJobTl(job.amountKurus),
                  showLineAfter: true,
                ),
                _Timeline068Step(
                  done: reached >= 2,
                  active: reached == 1,
                  icon: reached >= 2
                      ? Icons.check_rounded
                      : Icons.access_time_rounded,
                  title: 'Randevu oluşturuldu',
                  subtitle: scheduleSub,
                  showLineAfter: true,
                ),
                _Timeline068Step(
                  done: reached >= 3,
                  active: reached == 2,
                  icon: reached >= 3 ? Icons.check_rounded : null,
                  title: 'İşlemde',
                  subtitle: progressSub,
                  showLineAfter: true,
                ),
                _Timeline068Step(
                  done: released,
                  active: reached == 3 || halted,
                  alert: halted,
                  icon: released
                      ? Icons.check_rounded
                      : (halted ? Icons.pause_rounded : null),
                  title: 'Teslim ve onay',
                  subtitle: deliverySub,
                  showLineAfter: other != null,
                ),
                if (other != null)
                  ListTile(
                    key: const Key('job-068-message-row'),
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
                    title: Text(
                      viewerIsPro ? 'Müşteriye yaz' : 'Ustaya yaz',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing:
                        Icon(Icons.chevron_right_rounded, color: c.textMuted),
                    onTap: () {
                      if (syntheticMode) {
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Temsili önizleme: mesajlaşma gerçek kayıt açmaz (${job.requestCode}).',
                            ),
                          ),
                        );
                      } else {
                        router?.push('/messages/new/$other');
                      }
                    },
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('job-068-actions-cta'),
                onPressed: () => showJobActions069Sheet(
                  context,
                  ref,
                  job,
                  isPro: viewerIsPro,
                  syntheticPreview: syntheticMode,
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('İşlemler'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Timeline068Step extends StatelessWidget {
  const _Timeline068Step({
    required this.done,
    required this.active,
    required this.title,
    required this.subtitle,
    required this.showLineAfter,
    this.icon,
    this.alert = false,
  });

  final bool done;
  final bool active;
  final bool alert;
  final IconData? icon;
  final String title;
  final String subtitle;
  final bool showLineAfter;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final Color circleFill = done
        ? c.accentSecondary
        : (alert
            ? c.accentCoral.withValues(alpha: 0.14)
            : (active ? c.cta.withValues(alpha: 0.14) : c.bgSurface));
    final Color borderColor = done
        ? c.accentSecondary
        : (alert ? c.accentCoral : (active ? c.amberText : c.borderSubtle));
    final Color iconColor = done
        ? Colors.white
        : (alert ? c.accentCoral : c.amberText);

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
                    color: circleFill,
                    shape: BoxShape.circle,
                    border: Border.all(color: borderColor, width: 1.5),
                  ),
                  child: icon == null
                      ? null
                      : Icon(icon, size: 16, color: iconColor),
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
