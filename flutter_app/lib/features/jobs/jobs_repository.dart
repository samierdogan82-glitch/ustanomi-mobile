import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../legal/legal_texts.dart' show kLegalVersion, kWarrantyTerms;
import 'job_models.dart';
import 'receipt.dart';

const String kEscrowJobsPath = String.fromEnvironment('USTANOMI_JOBS_PATH',
    defaultValue: '/api/escrow_jobs.php');

/// `upload_document.php`: DAMAGE_REPORT photos are the dispute evidence.
const String kUploadDocumentPath = String.fromEnvironment(
    'USTANOMI_UPLOAD_DOCUMENT_PATH',
    defaultValue: '/api/upload_document.php');

abstract interface class JobsRepository {
  /// Jobs visible to the signed-in user (the server filters by role).
  Future<List<EscrowJob>> myJobs();

  /// `transition_escrow`; returns the status the server stored.
  Future<String> transition(int jobId, String nextStatus);

  /// The assigned pro says the work is finished (`mark_done`).
  Future<void> markDone(int jobId);

  Future<void> changeVisit(EscrowJob job, VisitAction action,
      {required bool isPro, DateTime? date});

  /// Customer moves the job to DISPUTED with a reason and a description
  /// (>= [kDisputeDescriptionMin] chars); returns the stored status.
  Future<String> openDispute(int jobId,
      {required String reasonCode, required String description});

  /// The assigned pro answers once (`dispute_reply`).
  Future<void> disputeReply(int jobId, String reply);

  /// Case + evidence + decision for one job (`action=dispute`).
  Future<DisputeDetail> dispute(int jobId);

  /// Payment receipt + the particulars agreed at checkout (`action=receipt`).
  Future<JobReceipt> receipt(int jobId);

  /// Attaches a DAMAGE_REPORT photo to the job; either party may.
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
      {void Function(double progress)? onProgress});
}

class ApiJobsRepository implements JobsRepository {
  ApiJobsRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<EscrowJob>> myJobs() async {
    final Object? r = await _api.get(kEscrowJobsPath);
    final Object? list = r is Map ? r['requests'] : r;
    if (list is! List) return const <EscrowJob>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            EscrowJob.fromJson(m.cast<String, Object?>()))
        .toList(growable: false);
  }

  Future<String> _transition(Map<String, Object?> body) async {
    final Object? r = await _api.post(kEscrowJobsPath, body);
    final Object? s = r is Map ? r['escrow_status'] : null;
    if (s is! String || s.isEmpty) throw ApiException('Durum güncellenemedi.');
    return s;
  }

  @override
  Future<String> transition(int jobId, String nextStatus) =>
      _transition(<String, Object?>{
        'action': 'transition_escrow',
        'request_id': jobId,
        'next_status': nextStatus,
      });

  @override
  Future<void> changeVisit(EscrowJob job, VisitAction action,
          {required bool isPro, DateTime? date}) =>
      _api.post(kEscrowJobsPath, <String, Object?>{
        'action': 'visit',
        'request_id': job.id,
        'operation': action.code,
        'revision': job.visit.revision,
        if (action == VisitAction.earlyStart) ...<String, Object?>{
          'text': job.visit.earlyText,
          'version': job.visit.earlyVersion,
        },
        if (date != null) 'timestamp': date.millisecondsSinceEpoch ~/ 1000,
      });

  @override
  Future<void> markDone(int jobId) => _api.post(kEscrowJobsPath,
      <String, Object?>{'action': 'mark_done', 'request_id': jobId});

  @override
  Future<String> openDispute(int jobId,
          {required String reasonCode, required String description}) =>
      _transition(<String, Object?>{
        'action': 'transition_escrow',
        'request_id': jobId,
        'next_status': JobAction.dispute.nextStatus,
        'reasonCode': reasonCode,
        'description': description.trim(),
      });

  @override
  Future<void> disputeReply(int jobId, String reply) =>
      _api.post(kEscrowJobsPath, <String, Object?>{
        'action': 'dispute_reply',
        'jobId': jobId,
        'reply': reply.trim(),
      });

  @override
  Future<DisputeDetail> dispute(int jobId) async {
    final Object? r = await _api.get(kEscrowJobsPath,
        query: <String, Object?>{'action': 'dispute', 'jobId': jobId});
    if (r is! Map) throw ApiException('İtiraz bilgisi alınamadı.');
    return DisputeDetail.fromJson(r.cast<String, Object?>());
  }

  @override
  Future<JobReceipt> receipt(int jobId) async {
    final Object? r = await _api.get(kEscrowJobsPath,
        query: <String, Object?>{'action': 'receipt', 'jobId': jobId});
    if (r is! Map) throw ApiException('Makbuz alınamadı.');
    return JobReceipt.fromJson(r.cast<String, Object?>());
  }

  @override
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
      {void Function(double progress)? onProgress}) async {
    final Object? r = await _api.upload(
      kUploadDocumentPath,
      fileField: 'document',
      filePath: filePath,
      fields: <String, Object?>{
        'doc_category': 'DAMAGE_REPORT',
        'service_request_id': jobId,
      },
      onProgress: onProgress,
    );
    final String name = r is Map ? '${r['stored_filename'] ?? ''}' : '';
    if (name.isEmpty) throw ApiException('Fotoğraf yüklenemedi.');
    // The list endpoint resolves the public URL; the name is enough here.
    return DisputeEvidence(id: 0, url: name, uploaderUserId: 0);
  }
}

/// In-memory jobs; the same list serves the demo customer and the demo pro.
class DemoJobsRepository implements JobsRepository {
  final List<EscrowJob> _jobs = <EscrowJob>[
    const EscrowJob(
      id: 1,
      requestCode: 'JOB-1-11',
      customerId: 1,
      masterId: 2,
      category: 'Elektrik',
      city: 'İstanbul',
      district: 'Kadıköy',
      title: 'Sigorta panosu yenileme',
      description: 'Eski tip sigortalar otomatiğe çevrilecek.',
      amountKurus: 165000,
      escrowStatus: 'WORK_IN_PROGRESS',
      paymentReference: 'UST-TX-20261201-7A1C9E2B',
      proName: 'Mehmet Kaya',
      proHandle: 'mehmet.elektrik',
      customerName: 'Ayşe K.',
    ),
    const EscrowJob(
      id: 2,
      requestCode: 'JOB-103-7',
      customerId: 9,
      masterId: 2,
      category: 'Klima & Kombi',
      city: 'Ankara',
      district: 'Çankaya',
      title: 'Kombi bakımı',
      description: 'Yıllık bakım, petek temizliği dahil.',
      amountKurus: 240000,
      escrowStatus: 'FUNDS_HELD_IN_POOL',
      paymentReference: 'UST-TX-20261202-4F0D3A91',
      proName: 'Mehmet Kaya',
      proHandle: 'mehmet.elektrik',
      customerName: 'Burak T.',
    ),
  ];

  final Map<int, DisputeCase> _cases = <int, DisputeCase>{};
  final Map<int, List<DisputeEvidence>> _evidence =
      <int, List<DisputeEvidence>>{};
  int _nextId = 1;

  /// Same table as the server (`can_transition_escrow`).
  static const Map<String, List<String>> allowed = <String, List<String>>{
    'PENDING_PAYMENT': <String>['FUNDS_HELD_IN_POOL', 'PAYMENT_FAILED'],
    'FUNDS_HELD_IN_POOL': <String>['WORK_IN_PROGRESS', 'REFUNDED', 'DISPUTED'],
    'WORK_IN_PROGRESS': <String>['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
    'DISPUTED': <String>['CUSTOMER_APPROVED_RELEASED', 'REFUNDED'],
  };

  @override
  Future<List<EscrowJob>> myJobs() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return List<EscrowJob>.unmodifiable(_jobs);
  }

  @override
  Future<JobReceipt> receipt(int jobId) async {
    final EscrowJob job = _jobs.firstWhere((EscrowJob j) => j.id == jobId,
        orElse: () =>
            throw ApiException('Bu iş için tamamlanmış bir ödeme yok.'));
    final int fee = (job.amountKurus * 1200 / 10000).round();
    return JobReceipt(
      jobId: job.id,
      reference: 'DEMO-${job.requestCode}',
      amountKurus: job.amountKurus,
      paymentStatus: 'HELD',
      paidAt: DateTime.now().subtract(const Duration(days: 1)),
      agreementHash:
          '9f2c1e7a4b3d5f60a1c2e3b4d5f6a7b8c9d0e1f2a3b4c5d6e7f8091a2b3c4d5e',
      agreement: <String, Object?>{
        'termsVersion': kLegalVersion,
        'pro': <String, Object?>{'name': job.proName ?? 'Uzman Demo'},
        'customer': <String, Object?>{'name': job.customerName ?? 'Siz'},
        'offer': <String, Object?>{
          'estimatedDuration': '1 İş Günü',
          'warranty': 'Ek garanti yok',
          'warrantyTerms': kWarrantyTerms['Ek garanti yok'],
        },
        'terms':
            'Ödeme güvenli havuzda tutulur; iş bitip müşteri onaylayana kadar uzmana geçmez.',
        'service': <String, Object?>{'title': job.title},
        'price': <String, Object?>{
          'proShareKurus': job.amountKurus - fee,
          'platformFeeKurus': fee,
        },
      },
    );
  }

  int _index(int jobId) {
    final int i = _jobs.indexWhere((EscrowJob j) => j.id == jobId);
    if (i < 0) throw ApiException('İş kaydı bulunamadı.', statusCode: 403);
    return i;
  }

  @override
  Future<void> changeVisit(EscrowJob job, VisitAction action,
      {required bool isPro, DateTime? date}) async {
    final int i = _index(job.id);
    final PaidVisit old = _jobs[i].visit;
    if (_jobs[i].escrowStatus != 'FUNDS_HELD_IN_POOL' ||
        old.refundPending ||
        old.revision != job.visit.revision) {
      throw ApiException('İş değişti. Listeyi yenileyin.', statusCode: 409);
    }
    final bool propose = action == VisitAction.propose;
    final bool accept = action == VisitAction.accept;
    final PaidVisit visit = PaidVisit(
        issue: switch (action) {
          VisitAction.cancel ||
          VisitAction.proAbsent ||
          VisitAction.customerAbsent =>
            action.code,
          VisitAction.accept => null,
          _ => old.issue,
        },
        at: accept ? old.offerAt : old.at,
        offerAt: propose ? date : null,
        offerBy: propose ? (isPro ? job.masterId : job.customerId) : null,
        revision: old.revision + 1);
    _jobs[i] = job.withStatus(job.escrowStatus, newVisit: visit);
  }

  @override
  Future<void> markDone(int jobId) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final int i = _index(jobId);
    if (_jobs[i].escrowStatus != 'WORK_IN_PROGRESS') {
      throw ApiException('Yalnız devam eden iş için bildirilebilir.',
          statusCode: 409);
    }
    _jobs[i] = _jobs[i].withWorkDone(DateTime.now());
  }

  @override
  Future<String> transition(int jobId, String nextStatus) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (nextStatus == 'DISPUTED') {
      // Same rule as the server: a dispute always carries its reason.
      throw ApiException('Lütfen itiraz nedenini seçin.', statusCode: 400);
    }
    return _apply(jobId, nextStatus);
  }

  String _apply(int jobId, String nextStatus) {
    final int i = _index(jobId);
    final List<String> next =
        allowed[_jobs[i].escrowStatus] ?? const <String>[];
    if (!next.contains(nextStatus) ||
        _jobs[i].visit.refundPending ||
        (nextStatus == 'WORK_IN_PROGRESS' && _jobs[i].visit.blocked)) {
      throw ApiException('Geçersiz Güvenli Havuz durum geçişi.',
          statusCode: 403);
    }
    _jobs[i] = _jobs[i].withStatus(nextStatus);
    return nextStatus;
  }

  @override
  Future<String> openDispute(int jobId,
      {required String reasonCode, required String description}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Map<String, String> errors =
        disputeDraftErrors(reasonCode: reasonCode, description: description);
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first, statusCode: 400);
    }
    final EscrowJob job = _jobs[_index(jobId)];
    final String stored = _apply(jobId, 'DISPUTED');
    _cases[jobId] = DisputeCase(
      id: _nextId++,
      jobId: jobId,
      openedByUserId: job.customerId,
      reasonCode: reasonCode,
      description: description.trim(),
      status: 'OPEN',
      createdAt: DateTime.now(),
    );
    return stored;
  }

  @override
  Future<void> disputeReply(int jobId, String reply) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final String? err = disputeReplyError(reply);
    if (err != null) throw ApiException(err, statusCode: 400);
    final DisputeCase? c = _cases[jobId];
    if (c == null) {
      throw ApiException('Bu iş için açık itiraz yok.', statusCode: 403);
    }
    if (!c.canReply) {
      throw ApiException('Bu itiraza zaten yanıt verildi.', statusCode: 403);
    }
    _cases[jobId] = c.withReply(reply.trim(), DateTime.now());
  }

  @override
  Future<DisputeDetail> dispute(int jobId) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final EscrowJob job = _jobs[_index(jobId)];
    return DisputeDetail(
      jobId: jobId,
      escrowStatus: job.escrowStatus,
      disputeCase: _cases[jobId],
      evidence: List<DisputeEvidence>.unmodifiable(
          _evidence[jobId] ?? const <DisputeEvidence>[]),
    );
  }

  @override
  Future<DisputeEvidence> uploadEvidence(int jobId, String filePath,
      {void Function(double progress)? onProgress}) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final EscrowJob job = _jobs[_index(jobId)];
    onProgress?.call(1);
    final DisputeEvidence e = DisputeEvidence(
      id: _nextId++,
      url: filePath,
      uploaderUserId: job.customerId,
      createdAt: DateTime.now(),
    );
    (_evidence[jobId] ??= <DisputeEvidence>[]).add(e);
    return e;
  }
}

final Provider<JobsRepository> jobsRepositoryProvider =
    Provider<JobsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiJobsRepository(api) : DemoJobsRepository();
});

class JobsController extends AsyncNotifier<List<EscrowJob>> {
  @override
  Future<List<EscrowJob>> build() => ref.watch(jobsRepositoryProvider).myJobs();

  Future<void> refresh() async {
    state = const AsyncLoading<List<EscrowJob>>();
    state =
        await AsyncValue.guard(() => ref.read(jobsRepositoryProvider).myJobs());
  }

  void _store(int jobId, String stored) {
    final List<EscrowJob> current = state.value ?? const <EscrowJob>[];
    state = AsyncData<List<EscrowJob>>(<EscrowJob>[
      for (final EscrowJob j in current)
        j.id == jobId ? j.withStatus(stored) : j,
    ]);
  }

  /// Applies the transition and shows the stored status at once; rethrows so
  /// the screen can report the server's message.
  Future<void> apply(EscrowJob job, JobAction action) async {
    if (action == JobAction.markDone) {
      await ref.read(jobsRepositoryProvider).markDone(job.id);
      final List<EscrowJob> list = state.value ?? const <EscrowJob>[];
      state = AsyncData<List<EscrowJob>>(<EscrowJob>[
        for (final EscrowJob j in list)
          j.id == job.id ? j.withWorkDone(DateTime.now()) : j
      ]);
      return;
    }
    final String stored = await ref
        .read(jobsRepositoryProvider)
        .transition(job.id, action.nextStatus);
    _store(job.id, stored);
  }

  /// Opens the dispute with its reason; the job turns DISPUTED at once.
  Future<void> openDispute(int jobId,
      {required String reasonCode, required String description}) async {
    final String stored = await ref
        .read(jobsRepositoryProvider)
        .openDispute(jobId, reasonCode: reasonCode, description: description);
    _store(jobId, stored);
    ref.invalidate(disputeProvider(jobId));
  }

  /// The pro's single reply; refreshes the dispute detail.
  Future<void> disputeReply(int jobId, String reply) async {
    await ref.read(jobsRepositoryProvider).disputeReply(jobId, reply);
    ref.invalidate(disputeProvider(jobId));
  }

  /// Uploads [paths] one by one as DAMAGE_REPORT evidence, then refreshes.
  Future<int> uploadEvidence(int jobId, List<String> paths) async {
    int done = 0;
    try {
      for (final String p in paths.take(kDisputeEvidenceMax)) {
        await ref.read(jobsRepositoryProvider).uploadEvidence(jobId, p);
        done++;
      }
    } finally {
      if (done > 0) ref.invalidate(disputeProvider(jobId));
    }
    return done;
  }
}

final AsyncNotifierProvider<JobsController, List<EscrowJob>> jobsProvider =
    AsyncNotifierProvider<JobsController, List<EscrowJob>>(JobsController.new);

/// Dispute center data for one job; invalidated after every write.
final disputeProvider = FutureProvider.family<DisputeDetail, int>(
    (Ref ref, int jobId) => ref.watch(jobsRepositoryProvider).dispute(jobId));
