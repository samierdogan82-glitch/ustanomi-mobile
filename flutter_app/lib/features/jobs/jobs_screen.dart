import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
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
  const JobsList({super.key});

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
      data: (List<EscrowJob> list) => RefreshIndicator(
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
                itemBuilder: (BuildContext context, int i) => EntranceAnimation(
                    index: i,
                    // What I am on this job decides the buttons: a pro who
                    // ordered it as a customer approves it as the customer.
                    key: ValueKey<int>(list[i].id),
                    child: _JobCard(
                        job: list[i],
                        isPro: isPro && list[i].customerId != myId)),
              ),
      ),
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
