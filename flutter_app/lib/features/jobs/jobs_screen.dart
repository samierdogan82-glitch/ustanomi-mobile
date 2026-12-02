import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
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
        backgroundColor: UstanomiTokens.bgPrimary,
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
              style: const TextStyle(color: UstanomiTokens.textMuted)),
          TextButton(
              onPressed: ref.read(jobsProvider.notifier).refresh,
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (List<EscrowJob> list) => RefreshIndicator(
        onRefresh: ref.read(jobsProvider.notifier).refresh,
        child: list.isEmpty
            ? ListView(children: const <Widget>[
                SizedBox(height: 120),
                Center(
                    child: Text('Henüz güvenli havuzda iş yok.',
                        style: TextStyle(color: UstanomiTokens.textMuted))),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int i) => EntranceAnimation(
                    index: i,
                    // What I am on this job decides the buttons: a pro who
                    // ordered it as a customer approves it as the customer.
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
    setState(() => _busy = true);
    try {
      await ref.read(jobsProvider.notifier).apply(job, action);
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(SnackBar(
          content: Text(switch (action) {
        JobAction.start => 'İş başlatıldı.',
        JobAction.markDone =>
          'Müşteriye bildirildi. ${job.autoReleaseDays} gün içinde yanıt gelmezse ödeme otomatik geçer.',
        // Released, not paid: the transfer goes out with the next payout batch.
        JobAction.approve =>
          'Ödeme onaylandı. ${_tl(UstanomiDomain.calculateEscrowSplitKurus(job.amountKurus).proPayoutKurus)} ustanın hak edişine eklendi; banka transferiyle ödenecek.',
        JobAction.dispute => 'İtiraz açıldı.',
      })));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: UstanomiTokens.accentCoral));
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
              leading: const Icon(Icons.delete_outline,
                  color: UstanomiTokens.accentCoral),
              title: const Text('Değerlendirmeyi sil',
                  style: TextStyle(color: UstanomiTokens.accentCoral)),
              onTap: () => Navigator.of(sheet).pop('delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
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
      messenger.showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: UstanomiTokens.accentCoral));
    }
  }

  /// Opens the review sheet on the root navigator and stores the draft.
  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final ReviewDraft? draft =
        await showReviewSheet(context, jobTitle: job.title);
    if (draft == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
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
      messenger.showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: UstanomiTokens.accentCoral));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<JobAction> actions = jobActionsFor(job.escrowStatus,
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
    final Color tone = switch (job.escrowStatus) {
      'CUSTOMER_APPROVED_RELEASED' => UstanomiTokens.accentSecondary,
      'DISPUTED' || 'REFUNDED' => UstanomiTokens.accentCoral,
      _ => UstanomiTokens.accentAmber,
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
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(job.statusLabel,
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tone)),
                ),
              ]),
              const SizedBox(height: 4),
              Text('${job.category} · ${job.city} · ${job.requestCode}',
                  style: const TextStyle(
                      color: UstanomiTokens.accentAmber, fontSize: 12)),
              const SizedBox(height: 6),
              Text(_tl(job.amountKurus), style: UstanomiTokens.tabularMono),
              if (job.paymentReference != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: <Widget>[
                    Expanded(
                      child: SelectableText(
                          'İşlem no: ${job.paymentReference}'
                          '${job.paidAt != null ? ' · ${_date(job.paidAt!)}' : ''}',
                          style: const TextStyle(
                              fontSize: 11.5, color: UstanomiTokens.textMuted)),
                    ),
                    TextButton(
                      key: Key('receipt-${job.id}'),
                      onPressed: () => showReceiptSheet(
                          context,
                          () =>
                              ref.read(jobsRepositoryProvider).receipt(job.id)),
                      child: const Text('Makbuz'),
                    ),
                  ]),
                ),
              if (job.escrowStatus == 'WORK_IN_PROGRESS' &&
                  job.autoReleaseAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      isPro
                          ? 'İşi bitirdiğini bildirdin. Müşteri onaylamazsa ödeme '
                              '${_date(job.autoReleaseAt!)} tarihinde otomatik geçer.'
                          : 'Usta işi bitirdiğini bildirdi. ${_date(job.autoReleaseAt!)} '
                              'tarihine kadar onaylamaz veya itiraz etmezsen ödeme otomatik ustaya geçer.',
                      style: const TextStyle(
                          fontSize: 12, color: UstanomiTokens.textMuted)),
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
                      avatar: const Icon(Icons.star_rounded,
                          size: 18, color: UstanomiTokens.accentAmber),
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
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                  for (final JobAction a in actions)
                    a == JobAction.dispute
                        ? OutlinedButton(
                            onPressed:
                                _busy ? null : () => _run(context, ref, a),
                            child: Text(a.label))
                        : FilledButton(
                            onPressed:
                                _busy ? null : () => _run(context, ref, a),
                            child: _busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : Text(a.label)),
                ]),
              ],
            ]),
      ),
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
    backgroundColor: UstanomiTokens.bgSurface,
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
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            const SizedBox(height: 12),
            _row('Toplam', _tl(s.totalKurus)),
            _row('Uzmana (%88)', _tl(s.proPayoutKurus)),
            _row('Platform (%12)', _tl(s.platformFeeKurus)),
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

Widget _row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: <Widget>[
        Expanded(
            child: Text(label,
                style: const TextStyle(color: UstanomiTokens.textMuted))),
        Text(value, style: UstanomiTokens.tabularMono),
      ]),
    );
