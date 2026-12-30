import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../social/social_models.dart' show relativeTimeTr;
import 'job_models.dart';
import 'jobs_repository.dart';
import '../../core/network/media_auth.dart';

/// Picks up to [remaining] photos; overridable in tests.
typedef DisputePhotoPicker = Future<List<String>> Function(int remaining);

final Provider<DisputePhotoPicker> disputePhotoPickerProvider =
    Provider<DisputePhotoPicker>((Ref ref) {
  return (int remaining) async {
    final ImagePicker picker = ImagePicker();
    if (remaining <= 1) {
      final XFile? f = await picker.pickImage(
          source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      return f == null ? const <String>[] : <String>[f.path];
    }
    final List<XFile> files = await picker.pickMultiImage(
        maxWidth: 1600, imageQuality: 85, limit: remaining);
    return files.take(remaining).map((XFile f) => f.path).toList();
  };
});

/// Opens the dispute center for [jobId] on the root navigator, through the
/// router when there is one (`/jobs/:jobId/dispute`).
void openDisputeScreen(BuildContext context, int jobId) {
  final GoRouter? router = GoRouter.maybeOf(context);
  if (router != null) {
    router.push('/jobs/$jobId/dispute');
    return;
  }
  Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => DisputeScreen(jobId: jobId)));
}

/// Uyuşmazlık merkezi: the customer opens the dispute with a reason,
/// description and photos; both parties follow the timeline (opened -> pro
/// reply -> decision); the pro answers once.
class DisputeScreen extends ConsumerWidget {
  const DisputeScreen({super.key, required this.jobId});
  final int jobId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isPro =
        ref.watch(authControllerProvider.select((AuthState s) => s.isPro));
    final int? myId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final AsyncValue<List<EscrowJob>> jobs = ref.watch(jobsProvider);
    final AsyncValue<DisputeDetail> detail = ref.watch(disputeProvider(jobId));
    final EscrowJob? job = jobs.value
            ?.cast<EscrowJob?>()
            .firstWhere((EscrowJob? j) => j!.id == jobId, orElse: () => null) ??
        detail.value?.job;

    String message(Object? e) => userMessage(e);
    Widget body;
    if (jobs.isLoading && job == null) {
      body = const SkeletonList(count: 3);
    } else if (jobs.hasError && job == null) {
      body = _Message(message(jobs.error),
          retry: () => ref.invalidate(jobsProvider));
    } else if (job == null && detail.hasError) {
      // Riverpod keeps a failed provider "loading" while it retries, so the
      // error is checked first or the skeleton would never go away.
      body = const _Message('İş kaydı bulunamadı.');
    } else if (job == null && detail.isLoading) {
      body = const SkeletonList(count: 3);
    } else if (job == null) {
      body = const _Message('İş kaydı bulunamadı.');
    } else if (detail.isLoading && !detail.hasValue) {
      body = const SkeletonList(count: 3);
    } else if (detail.hasError) {
      body = _Message(message(detail.error),
          retry: () => ref.invalidate(disputeProvider(jobId)));
    } else {
      final bool jobIsPro = isPro && job.customerId != myId;
      final DisputeDetail d = detail.requireValue;
      final DisputeCase? c = d.disputeCase;
      if (c != null) {
        body = _DisputeDetailView(job: job, detail: d, isPro: jobIsPro);
      } else if (jobActionsFor(job.escrowStatus,
              isPro: jobIsPro, workDone: job.workDoneAt != null)
          .contains(JobAction.dispute)) {
        // Same rule as the "İtiraz et" button on the job card (and the
        // server): also a paid job the pro never started.
        body = _DisputeForm(job: job);
      } else {
        body = const _Message('Bu iş için açık bir itiraz yok.');
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('Uyuşmazlık merkezi'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: body,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.retry});
  final String text;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted)),
            if (retry != null)
              TextButton(onPressed: retry, child: const Text('Tekrar dene')),
          ]),
        ),
      );
}

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

Widget _jobHeader(BuildContext context, EscrowJob job, {Widget? trailing}) =>
    Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: <Widget>[
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(job.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('${job.category} · ${job.city} · ${job.requestCode}',
                      style: TextStyle(
                          color: context.colors.amberText, fontSize: 12)),
                  const SizedBox(height: 6),
                  Text(_tl(job.amountKurus), style: UstanomiTokens.tabularMono),
                ]),
          ),
          if (trailing != null) trailing,
        ]),
      ),
    );

// ---------------------------------------------------------------------------
// Open form (customer, job in progress)
// ---------------------------------------------------------------------------

class _DisputeForm extends ConsumerStatefulWidget {
  const _DisputeForm({required this.job});
  final EscrowJob job;

  @override
  ConsumerState<_DisputeForm> createState() => _DisputeFormState();
}

class _DisputeFormState extends ConsumerState<_DisputeForm> {
  DisputeReason? _reason;
  final TextEditingController _description = TextEditingController();
  final List<String> _photos = <String>[];
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final int remaining = kDisputeEvidenceMax - _photos.length;
    if (remaining <= 0) return;
    final List<String> picked =
        await ref.read(disputePhotoPickerProvider)(remaining);
    if (!mounted || picked.isEmpty) return;
    setState(() => _photos.addAll(picked.take(remaining)));
  }

  Future<void> _submit() async {
    final Map<String, String> errors = disputeDraftErrors(
        reasonCode: _reason?.code, description: _description.text);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    final JobsController jobs = ref.read(jobsProvider.notifier);
    try {
      await jobs.openDispute(widget.job.id,
          reasonCode: _reason!.code, description: _description.text);
      HapticFeedback.mediumImpact();
      String note = 'İtiraz açıldı; uzman ve destek ekibi bilgilendirildi.';
      if (_photos.isNotEmpty) {
        try {
          final int n = await jobs.uploadEvidence(widget.job.id, _photos);
          note = 'İtiraz açıldı, $n fotoğraf eklendi.';
        } on ApiException catch (e) {
          note = 'İtiraz açıldı; fotoğraflar yüklenemedi: ${e.message}';
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(note)));
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        _jobHeader(context, widget.job),
        const SizedBox(height: 16),
        const Text('İtiraz nedeni',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
          for (final DisputeReason r in DisputeReason.values)
            ChoiceChip(
              label: Text(r.label),
              selected: _reason == r,
              onSelected: _busy
                  ? null
                  : (bool v) => setState(() {
                        _reason = v ? r : null;
                        _errors = Map<String, String>.of(_errors)
                          ..remove('reasonCode');
                      }),
            ),
        ]),
        if (_errors['reasonCode'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_errors['reasonCode']!,
                style:
                    TextStyle(color: context.colors.accentCoral, fontSize: 12)),
          ),
        const SizedBox(height: 16),
        const Text('Sorunu açıklayın',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          enabled: !_busy,
          minLines: 4,
          maxLines: 8,
          maxLength: kDisputeTextMax,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText:
                'Ne oldu, ne eksik kaldı? En az $kDisputeDescriptionMin karakter.',
            errorText: _errors['description'],
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_errors.containsKey('description')) {
              setState(() => _errors = Map<String, String>.of(_errors)
                ..remove('description'));
            }
          },
        ),
        const SizedBox(height: 12),
        Text('Fotoğraflar (${_photos.length}/$kDisputeEvidenceMax)',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        _PhotoStrip(
          paths: _photos,
          onAdd: _busy || _photos.length >= kDisputeEvidenceMax ? null : _pick,
          onRemove:
              _busy ? null : (int i) => setState(() => _photos.removeAt(i)),
        ),
        const SizedBox(height: 8),
        Text(
            'Ödemen iş onaylanana kadar PayTR\'de bekler. İtirazını uzman yanıtlayabilir. Destek ekibi kanıtları inceler.',
            style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.gavel_rounded, size: 18),
          label: const Text('İtiraz aç'),
        ),
      ],
    );
  }
}

/// Local photo thumbnails with an add tile; [onRemove] shows an X.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.paths, this.onAdd, this.onRemove});
  final List<String> paths;
  final VoidCallback? onAdd;
  final void Function(int index)? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (int i = 0; i < paths.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(children: <Widget>[
                _Thumb(url: paths[i]),
                if (onRemove != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: InkWell(
                      onTap: () => onRemove!(i),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                            color: context.colors.bgPrimary,
                            shape: BoxShape.circle),
                        child: const Icon(Icons.close, size: 14),
                      ),
                    ),
                  ),
              ]),
            ),
          if (onAdd != null)
            Semantics(
              button: true,
              label: 'Fotoğraf ekle',
              child: InkWell(
                onTap: onAdd,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 84,
                  decoration: BoxDecoration(
                    border: Border.all(color: context.colors.borderSubtle),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.add_a_photo_outlined,
                      color: context.colors.textMuted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => ColoredBox(
          color: context.colors.bgElevated,
          child: Icon(Icons.image_outlined, color: context.colors.textMuted),
        );
    Widget img;
    if (url.startsWith('http')) {
      img = Image.network(url,
          headers: MediaAuth.headersFor(url),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder());
    } else if (url.isNotEmpty && File(url).existsSync()) {
      img = Image.file(File(url),
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder());
    } else {
      img = placeholder();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(dimension: 84, child: img),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail: timeline + evidence + pro reply
// ---------------------------------------------------------------------------

class _DisputeDetailView extends ConsumerStatefulWidget {
  const _DisputeDetailView(
      {required this.job, required this.detail, required this.isPro});
  final EscrowJob job;
  final DisputeDetail detail;
  final bool isPro;

  @override
  ConsumerState<_DisputeDetailView> createState() => _DisputeDetailViewState();
}

class _DisputeDetailViewState extends ConsumerState<_DisputeDetailView> {
  final TextEditingController _reply = TextEditingController();
  String? _replyError;
  bool _busy = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _sendReply() async {
    final String? err = disputeReplyError(_reply.text);
    setState(() => _replyError = err);
    if (err != null) return;
    setState(() => _busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      await ref
          .read(jobsProvider.notifier)
          .disputeReply(widget.job.id, _reply.text);
      HapticFeedback.lightImpact();
      messenger.showSnackBar(
          const SnackBar(content: Text('Yanıtın müşteriye iletildi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPhotos(int remaining) async {
    final List<String> picked =
        await ref.read(disputePhotoPickerProvider)(remaining);
    if (!mounted || picked.isEmpty) return;
    setState(() => _busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      final int n = await ref
          .read(jobsProvider.notifier)
          .uploadEvidence(widget.job.id, picked);
      messenger.showSnackBar(SnackBar(content: Text('$n fotoğraf eklendi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final DisputeDetail d = widget.detail;
    final DisputeCase c = d.disputeCase!;
    final List<DisputeTimelineEntry> steps = disputeTimeline(d);
    final int remaining = d.remainingSlots;
    final bool canAttach = !c.isResolved && remaining > 0;
    final String evidenceHeader = d.myEvidenceCount != null
        ? 'Kanıtlar (${d.evidence.length}) · Senin eklediklerin ${d.myEvidenceCount}/${d.evidenceMax}'
        : 'Kanıtlar (${d.evidence.length}/${d.evidenceMax})';
    final Color tone = c.isResolved
        ? context.colors.accentSecondary
        : context.colors.accentCoral;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        _jobHeader(context, widget.job,
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tone.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(disputeStatusLabel(c.status),
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700, color: tone)),
            )),
        const SizedBox(height: 16),
        const Text('Zaman çizelgesi',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (int i = 0; i < steps.length; i++)
          _TimelineRow(entry: steps[i], last: i == steps.length - 1),
        if (d.decision != null) ...<Widget>[
          const SizedBox(height: 8),
          _DecisionCard(decision: d.decision!),
        ],
        const SizedBox(height: 16),
        Text(evidenceHeader,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (d.evidence.isEmpty && !canAttach)
          Text('Fotoğraf eklenmedi.',
              style: TextStyle(color: context.colors.textMuted)),
        _PhotoStrip(
          paths: d.evidence.map((DisputeEvidence e) => e.url).toList(),
          onAdd: canAttach && !_busy ? () => _addPhotos(remaining) : null,
        ),
        if (widget.isPro && c.canReply) ...<Widget>[
          const SizedBox(height: 16),
          const Text('Yanıtın', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Tek bir yanıt hakkın var; müşteri ve destek ekibi görür.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
          const SizedBox(height: 8),
          TextField(
            controller: _reply,
            enabled: !_busy,
            minLines: 3,
            maxLines: 6,
            maxLength: kDisputeTextMax,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Durumu kendi açından anlat.',
              errorText: _replyError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_replyError != null) setState(() => _replyError = null);
            },
          ),
          const SizedBox(height: 8),
          FilledButton(
              onPressed: _busy ? null : _sendReply,
              child: const Text('Yanıtı gönder')),
        ],
        if (!widget.isPro && !c.isResolved) ...<Widget>[
          const SizedBox(height: 16),
          Text(
              'Sorun çözüldüyse işler listesinden ödemeyi yine de serbest bırakabilirsin.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        ],
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.last});
  final DisputeTimelineEntry entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final Color dot = entry.done
        ? context.colors.accentSecondary
        : context.colors.borderSubtle;
    return IntrinsicHeight(
      child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Column(children: <Widget>[
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              if (!last)
                Expanded(
                    child: Container(
                        width: 2,
                        color: context.colors.borderSubtle,
                        margin: const EdgeInsets.symmetric(vertical: 2))),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(children: <Widget>[
                        Expanded(
                          child: Text(entry.title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: entry.done
                                      ? context.colors.textPrimary
                                      : context.colors.textMuted)),
                        ),
                        if (entry.at != null)
                          Text(relativeTimeTr(entry.at!),
                              style: TextStyle(
                                  color: context.colors.textMuted,
                                  fontSize: 11)),
                      ]),
                      if (entry.body.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(entry.body,
                              style: TextStyle(
                                  color: entry.done
                                      ? context.colors.textPrimary
                                      : context.colors.textMuted,
                                  fontSize: 13)),
                        ),
                    ]),
              ),
            ),
          ]),
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({required this.decision});
  final DisputeDecision decision;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, int kurus) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: <Widget>[
            Expanded(
                child: Text(label,
                    style: TextStyle(color: context.colors.textMuted))),
            Text(_tl(kurus), style: UstanomiTokens.tabularMono),
          ]),
        );
    return Card(
      color: context.colors.bgElevated,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('Karar',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              row('Müşteriye iade', decision.refundKurus),
              row('Uzmana ödeme', decision.payoutKurus),
              row('Platform payı', decision.feeKurus),
            ]),
      ),
    );
  }
}
