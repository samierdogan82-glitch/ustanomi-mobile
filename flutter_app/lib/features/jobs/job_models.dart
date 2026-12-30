import '../messages/messages_models.dart' show parseServerTime;

/// An escrow job (`service_requests` row via `api/escrow_jobs.php`).
class EscrowJob {
  const EscrowJob({
    required this.id,
    required this.requestCode,
    required this.customerId,
    required this.masterId,
    required this.category,
    required this.city,
    required this.district,
    this.serviceLocation = 'CUSTOMER',
    this.visitKind = 'START',
    this.privateAddress,
    required this.title,
    required this.description,
    required this.amountKurus,
    required this.escrowStatus,
    this.createdAt,
    this.workDoneAt,
    this.reviewAfterDays = 7,
    this.visit = const PaidVisit(),
    this.paymentReference,
    this.paidAt,
    this.proName,
    this.proHandle,
    this.customerName,
  });

  /// The other side of the job, as the list shows it.
  final String? proName;
  final String? proHandle;
  final String? customerName;

  final int id;
  final String requestCode;
  final int customerId;
  final int? masterId;
  final String category;
  final String city;
  final String district;
  final String serviceLocation;
  final String visitKind;
  final String? privateAddress;
  final String title;
  final String description;
  final int amountKurus; // agreed_amount_cents is kuruş
  final String escrowStatus;
  final DateTime? createdAt;

  /// The pro said the work is finished (local time); null until then.
  final DateTime? workDoneAt;

  /// Days after [workDoneAt] before the delivery goes to review.
  final int reviewAfterDays;
  final PaidVisit visit;

  /// Receipt: the payment provider's reference and when it was taken
  /// (escrow_transactions); null before the payment went through.
  final String? paymentReference;
  final DateTime? paidAt;

  /// Review deadline for an unanswered delivery.
  DateTime? get reviewDueAt => workDoneAt?.add(Duration(days: reviewAfterDays));

  factory EscrowJob.fromJson(Map<String, Object?> j) => EscrowJob(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        requestCode: '${j['request_code'] ?? j['requestCode'] ?? ''}',
        customerId: int.tryParse('${j['customer_id'] ?? 0}') ?? 0,
        masterId: int.tryParse('${j['master_id'] ?? ''}'),
        category: '${j['category'] ?? ''}'.replaceAll('&amp;', '&'),
        city: '${j['city'] ?? ''}',
        district: '${j['district'] ?? ''}',
        serviceLocation:
            j['service_location'] == 'WORKSHOP' ? 'WORKSHOP' : 'CUSTOMER',
        visitKind: j['visit_kind'] == 'SURVEY' ? 'SURVEY' : 'START',
        privateAddress: j['private_address'] as String?,
        title: '${j['title'] ?? ''}',
        description: '${j['description'] ?? ''}',
        amountKurus: int.tryParse('${j['agreed_amount_cents'] ?? 0}') ?? 0,
        escrowStatus: '${j['escrow_status'] ?? 'PENDING_PAYMENT'}',
        // Server times are UTC.
        visit: PaidVisit.fromJson(j['visit']),
        createdAt:
            j['created_at'] == null ? null : parseServerTime(j['created_at']),
        workDoneAt: j['work_done_at'] == null
            ? null
            : parseServerTime(j['work_done_at']),
        reviewAfterDays: int.tryParse('${j['review_after_days'] ?? 7}') ?? 7,
        paymentReference: j['payment_reference'] is String &&
                '${j['payment_reference']}'.isNotEmpty
            ? j['payment_reference'] as String
            : null,
        paidAt: j['paid_at'] == null ? null : parseServerTime(j['paid_at']),
        proName: _text(j['pro_name']),
        proHandle: _text(j['pro_handle']),
        customerName: _text(j['customer_name']),
      );

  static String? _text(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;

  EscrowJob withStatus(String status, {PaidVisit? newVisit}) => EscrowJob(
        visit: newVisit ?? visit,
        id: id,
        requestCode: requestCode,
        customerId: customerId,
        masterId: masterId,
        category: category,
        city: city,
        district: district,
        serviceLocation: serviceLocation,
        visitKind: visitKind,
        title: title,
        description: description,
        amountKurus: amountKurus,
        privateAddress:
            (status == 'FUNDS_HELD_IN_POOL' || status == 'WORK_IN_PROGRESS') &&
                    !(newVisit ?? visit).refundPending
                ? privateAddress
                : null,
        escrowStatus: status,
        createdAt: createdAt,
        workDoneAt: workDoneAt,
        reviewAfterDays: reviewAfterDays,
        paymentReference: paymentReference,
        paidAt: paidAt,
        proName: proName,
        proHandle: proHandle,
        customerName: customerName,
      );

  EscrowJob withWorkDone(DateTime at) => EscrowJob(
        id: id,
        requestCode: requestCode,
        customerId: customerId,
        masterId: masterId,
        category: category,
        city: city,
        district: district,
        serviceLocation: serviceLocation,
        visitKind: visitKind,
        title: title,
        description: description,
        amountKurus: amountKurus,
        escrowStatus: escrowStatus,
        createdAt: createdAt,
        privateAddress: privateAddress,
        workDoneAt: at,
        visit: visit,
        reviewAfterDays: reviewAfterDays,
        paymentReference: paymentReference,
        paidAt: paidAt,
        proName: proName,
        proHandle: proHandle,
        customerName: customerName,
      );

  String get statusLabel =>
      escrowStatus == 'FUNDS_HELD_IN_POOL' && visit.refundPending
          ? 'İade bekleniyor'
          : escrowStatusLabel(escrowStatus);
  bool get isFinal =>
      escrowStatus == 'CUSTOMER_APPROVED_RELEASED' ||
      escrowStatus == 'REFUNDED' ||
      escrowStatus == 'PAYMENT_FAILED';
}

String escrowStatusLabel(String status) => switch (status) {
      'PENDING_PAYMENT' => 'Ödeme bekleniyor',
      'FUNDS_HELD_IN_POOL' => 'İş onayı bekleniyor',
      'WORK_IN_PROGRESS' => 'İş devam ediyor',
      'CUSTOMER_APPROVED_RELEASED' => 'Ödeme serbest bırakıldı',
      'DISPUTED' => 'İtiraz açıldı',
      'REFUNDED' => 'İade edildi',
      'PAYMENT_FAILED' => 'Ödeme başarısız',
      _ => status,
    };

class PaidVisit {
  const PaidVisit(
      {this.issue,
      this.at,
      this.endAt,
      this.offerAt,
      this.offerBy,
      this.revision = 0,
      this.earlyText,
      this.earlyVersion,
      this.acceptedAt,
      this.earlyUntil});
  final String? earlyText;
  final String? earlyVersion;
  final DateTime? acceptedAt;
  final DateTime? earlyUntil;
  bool get needsConsent => earlyText != null && acceptedAt == null;
  final String? issue;
  final DateTime? at;
  final DateTime? endAt;
  final DateTime? offerAt;
  final int? offerBy;
  final int revision;

  factory PaidVisit.fromJson(Object? data) {
    if (data is! Map<String, Object?>) return const PaidVisit();
    DateTime? local(String key) => DateTime.tryParse('${data[key]}')?.toLocal();
    final Map<String, Object?>? consent =
        data['consent'] as Map<String, Object?>?;
    final Map<String, Object?>? prompt =
        consent ?? data['early_prompt'] as Map<String, Object?>?;
    return PaidVisit(
        earlyText: prompt?['text'] as String?,
        earlyVersion: prompt?['version'] as String?,
        acceptedAt: DateTime.tryParse('${consent?['accepted_at']}')?.toLocal(),
        earlyUntil: local('early_until'),
        issue: data['issue'] as String?,
        at: local('at'),
        endAt: local('end_at'),
        offerAt: local('offer_at'),
        offerBy: data['offer_by'] as int?,
        revision: data['revision'] as int? ?? 0);
  }

  bool get refundPending => issue == 'CANCELLED' || issue == 'PRO_ABSENT';
  bool get future => at?.isAfter(DateTime.now()) ?? false;
  bool get blocked =>
      issue != null || offerAt != null || future || needsConsent;
}

enum VisitAction {
  earlyStart('EARLY_START', 'Erken başlama onayı'),
  cancel('CANCELLED', 'İşi iptal et'),
  proAbsent('PRO_ABSENT', 'Usta gelmedi'),
  customerAbsent('CUSTOMER_ABSENT', 'Müşteriyi bulamadım'),
  propose('PROPOSE', 'Yeni tarih öner'),
  accept('ACCEPT', 'Tarihi kabul et'),
  decline('DECLINE', 'Öneriyi reddet'),
  withdraw('WITHDRAW', 'Öneriyi geri çek');

  const VisitAction(this.code, this.label);
  final String code;
  final String label;
}

/// A transition the viewer may trigger on a job.
enum JobAction {
  start('WORK_IN_PROGRESS', 'İşe başla'),

  /// Not a status change: the pro says the work is finished (`mark_done`).
  markDone('WORK_IN_PROGRESS', 'İşi bitirdim'),
  approve('CUSTOMER_APPROVED_RELEASED', 'İşi onayla, ödemeyi serbest bırak'),
  dispute('DISPUTED', 'İtiraz et');

  const JobAction(this.nextStatus, this.label);
  final String nextStatus;
  final String label;
}

/// Mirrors `escrow_actions_for()` on the server: the pro starts the work,
/// the customer releases the money or disputes; refunds are admin-only.
List<JobAction> jobActionsFor(String status,
    {required bool isPro, bool workDone = false}) {
  if (isPro) {
    return switch (status) {
      'FUNDS_HELD_IN_POOL' => const <JobAction>[JobAction.start],
      'WORK_IN_PROGRESS' when !workDone => const <JobAction>[
          JobAction.markDone
        ],
      _ => const <JobAction>[],
    };
  }
  return switch (status) {
    // Paid but never started: the customer can dispute (refund decided by Ustanomi).
    'FUNDS_HELD_IN_POOL' => const <JobAction>[JobAction.dispute],
    'WORK_IN_PROGRESS' => const <JobAction>[
        JobAction.approve,
        JobAction.dispute
      ],
    'DISPUTED' => const <JobAction>[JobAction.approve],
    _ => const <JobAction>[],
  };
}

// ---------------------------------------------------------------------------
// Dispute center (`dispute_cases`, `api/escrow_jobs.php?action=dispute`).
// Mirrors the pure helpers in includes/escrow-jobs.php.
// ---------------------------------------------------------------------------

/// Why the customer disputes; codes are the `reason_code` ENUM.
enum DisputeReason {
  notStarted('NOT_STARTED', 'İşe başlanmadı'),
  incomplete('INCOMPLETE', 'İş tamamlanmadı'),
  poorQuality('POOR_QUALITY', 'İşçilik kalitesi düşük'),
  damage('DAMAGE', 'Hasar oluştu'),
  overcharge('OVERCHARGE', 'Fazla ücret istendi'),
  other('OTHER', 'Diğer');

  const DisputeReason(this.code, this.label);
  final String code;
  final String label;

  static DisputeReason? byCode(String code) {
    for (final DisputeReason r in values) {
      if (r.code == code) return r;
    }
    return null;
  }
}

const int kDisputeDescriptionMin = 20;
const int kDisputeTextMax = 2000;
const int kDisputeEvidenceMax = 5;

/// Field -> message, same rules as `dispute_payload_errors()` on the server.
Map<String, String> disputeDraftErrors(
    {required String? reasonCode, required String description}) {
  final Map<String, String> errors = <String, String>{};
  if (reasonCode == null || reasonCode.isEmpty) {
    errors['reasonCode'] = 'Lütfen itiraz nedenini seçin.';
  } else if (DisputeReason.byCode(reasonCode) == null) {
    errors['reasonCode'] = 'Geçersiz itiraz nedeni.';
  }
  final int len = description.trim().length;
  if (len < kDisputeDescriptionMin) {
    errors['description'] =
        'Sorunu en az $kDisputeDescriptionMin karakterle açıklayın.';
  } else if (len > kDisputeTextMax) {
    errors['description'] =
        'Açıklama en fazla $kDisputeTextMax karakter olabilir.';
  }
  return errors;
}

/// `dispute_reply_errors()`: the pro's single answer.
String? disputeReplyError(String reply) {
  final String text = reply.trim();
  if (text.isEmpty) return 'Yanıt boş olamaz.';
  if (text.length > kDisputeTextMax) {
    return 'Yanıt en fazla $kDisputeTextMax karakter olabilir.';
  }
  return null;
}

String disputeStatusLabel(String status) => switch (status) {
      'OPEN' => 'İtiraz açık',
      'PRO_REPLIED' => 'Destek ekibi inceliyor',
      'RESOLVED_CUSTOMER' => 'Müşteri lehine sonuçlandı',
      'RESOLVED_PRO' => 'Uzman lehine sonuçlandı',
      'RESOLVED_SPLIT' => 'Kısmi uzlaşma ile sonuçlandı',
      _ => status,
    };

String? _text(Object? v) {
  if (v == null) return null;
  final String s = '$v';
  return s.isEmpty ? null : s;
}

/// A `dispute_cases` row.
class DisputeCase {
  const DisputeCase({
    required this.id,
    required this.jobId,
    required this.openedByUserId,
    required this.reasonCode,
    required this.description,
    required this.status,
    required this.createdAt,
    this.proReply,
    this.repliedAt,
    this.resolvedAt,
    this.decisionNote,
  });

  final int id;
  final int jobId;
  final int openedByUserId;
  final String reasonCode;
  final String description;
  final String status;
  final DateTime createdAt;
  final String? proReply;
  final DateTime? repliedAt;
  final DateTime? resolvedAt;
  final String? decisionNote;

  String get reasonLabel =>
      DisputeReason.byCode(reasonCode)?.label ?? DisputeReason.other.label;
  bool get hasReply => (proReply ?? '').isNotEmpty;
  bool get canReply => status == 'OPEN';
  bool get isResolved => status.startsWith('RESOLVED_');

  factory DisputeCase.fromJson(Map<String, Object?> j) {
    int n(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    DateTime? t(String k) => _text(j[k]) == null ? null : parseServerTime(j[k]);
    return DisputeCase(
      id: n('id'),
      jobId: n('jobId'),
      openedByUserId: n('openedByUserId'),
      reasonCode: '${j['reasonCode'] ?? 'OTHER'}',
      description: '${j['description'] ?? ''}',
      status: '${j['status'] ?? 'OPEN'}',
      createdAt: t('createdAt') ?? DateTime.now(),
      proReply: _text(j['proReply']),
      repliedAt: t('repliedAt'),
      resolvedAt: t('resolvedAt'),
      decisionNote: _text(j['decisionNote']),
    );
  }

  DisputeCase withReply(String reply, DateTime at) => DisputeCase(
        id: id,
        jobId: jobId,
        openedByUserId: openedByUserId,
        reasonCode: reasonCode,
        description: description,
        status: 'PRO_REPLIED',
        createdAt: createdAt,
        proReply: reply,
        repliedAt: at,
        resolvedAt: resolvedAt,
        decisionNote: decisionNote,
      );
}

/// A DAMAGE_REPORT photo attached to the job by either party.
class DisputeEvidence {
  const DisputeEvidence({
    required this.id,
    required this.url,
    required this.uploaderUserId,
    this.mime = 'image/jpeg',
    this.createdAt,
  });
  final int id;

  /// `http(s)://` on the server, a local file path in the demo.
  final String url;
  final int uploaderUserId;
  final String mime;
  final DateTime? createdAt;

  bool get isRemote => url.startsWith('http');

  factory DisputeEvidence.fromJson(Map<String, Object?> j) => DisputeEvidence(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        url: '${j['url'] ?? ''}',
        uploaderUserId: int.tryParse('${j['uploaderUserId'] ?? 0}') ?? 0,
        mime: '${j['mime'] ?? 'image/jpeg'}',
        createdAt: _text(j['createdAt']) == null
            ? null
            : parseServerTime(j['createdAt']),
      );
}

/// The admin's ruling (`escrow_dispute_decisions`).
class DisputeDecision {
  const DisputeDecision({
    required this.finalDecision,
    required this.refundKurus,
    required this.payoutKurus,
    required this.feeKurus,
    required this.reason,
    this.createdAt,
  });
  final String finalDecision;
  final int refundKurus;
  final int payoutKurus;
  final int feeKurus;
  final String reason;
  final DateTime? createdAt;

  String get label => switch (finalDecision) {
        'RELEASE_FULL_TO_PRO' => 'Ödemenin tamamı uzmana aktarıldı.',
        'FULL_REFUND_TO_CUSTOMER' => 'Ödemenin tamamı müşteriye iade edildi.',
        'PARTIAL_SETTLEMENT' =>
          'Kısmi uzlaşma: ödeme uzman ve müşteri arasında bölündü.',
        _ => finalDecision,
      };

  factory DisputeDecision.fromJson(Map<String, Object?> j) {
    int n(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    return DisputeDecision(
      finalDecision: '${j['finalDecision'] ?? ''}',
      refundKurus: n('refundKurus'),
      payoutKurus: n('payoutKurus'),
      feeKurus: n('feeKurus'),
      reason: '${j['reason'] ?? ''}',
      createdAt: _text(j['createdAt']) == null
          ? null
          : parseServerTime(j['createdAt']),
    );
  }
}

/// Everything the dispute screen shows for one job.
class DisputeDetail {
  const DisputeDetail({
    required this.jobId,
    required this.escrowStatus,
    this.disputeCase,
    this.evidence = const <DisputeEvidence>[],
    this.decision,
    this.job,
    this.myEvidenceCount,
    this.evidenceMax = kDisputeEvidenceMax,
    this.evidenceRemaining,
  });
  final int jobId;
  final String escrowStatus;

  /// The job itself (server `job`), so the dispute screen also works for a
  /// job that is not among the first 100 of the jobs list.
  final EscrowJob? job;
  final DisputeCase? disputeCase;
  final List<DisputeEvidence> evidence;
  final DisputeDecision? decision;

  /// Per-party evidence quota returned by the server (null on legacy/demo
  /// payloads, in which case [remainingSlots] falls back to total count).
  final int? myEvidenceCount;
  final int evidenceMax;
  final int? evidenceRemaining;

  int get remainingSlots =>
      evidenceRemaining ??
      (evidenceMax - evidence.length).clamp(0, evidenceMax);

  factory DisputeDetail.fromJson(Map<String, Object?> j) {
    final Object? c = j['case'];
    final Object? d = j['decision'];
    final Object? ev = j['evidence'];
    final Object? jb = j['job'];
    return DisputeDetail(
      jobId: int.tryParse('${j['jobId'] ?? 0}') ?? 0,
      escrowStatus: '${j['escrowStatus'] ?? ''}',
      job: jb is Map ? EscrowJob.fromJson(jb.cast<String, Object?>()) : null,
      disputeCase:
          c is Map ? DisputeCase.fromJson(c.cast<String, Object?>()) : null,
      decision:
          d is Map ? DisputeDecision.fromJson(d.cast<String, Object?>()) : null,
      evidence: ev is List
          ? ev
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> m) =>
                  DisputeEvidence.fromJson(m.cast<String, Object?>()))
              .toList(growable: false)
          : const <DisputeEvidence>[],
      myEvidenceCount: j['myEvidenceCount'] == null
          ? null
          : int.tryParse('${j['myEvidenceCount']}'),
      evidenceMax: int.tryParse('${j['evidenceMax'] ?? kDisputeEvidenceMax}') ??
          kDisputeEvidenceMax,
      evidenceRemaining: j['evidenceRemaining'] == null
          ? null
          : int.tryParse('${j['evidenceRemaining']}'),
    );
  }
}

/// One row of the opened -> pro reply -> decision timeline.
class DisputeTimelineEntry {
  const DisputeTimelineEntry({
    required this.key,
    required this.title,
    required this.body,
    required this.done,
    this.at,
  });
  final String key;
  final String title;
  final String body;
  final bool done;
  final DateTime? at;
}

/// Same three steps as `dispute_timeline()` on the server.
List<DisputeTimelineEntry> disputeTimeline(DisputeDetail d) {
  final DisputeCase? c = d.disputeCase;
  if (c == null) return const <DisputeTimelineEntry>[];
  final DisputeDecision? dec = d.decision;
  final String note = (dec?.reason ?? '').trim();
  return <DisputeTimelineEntry>[
    DisputeTimelineEntry(
      key: 'opened',
      title: 'İtiraz açıldı',
      body: '${c.reasonLabel} · ${c.description}',
      done: true,
      at: c.createdAt,
    ),
    DisputeTimelineEntry(
      key: 'pro_reply',
      title: c.hasReply ? 'Uzman yanıtladı' : 'Uzman yanıtı bekleniyor',
      body: c.proReply ?? '',
      done: c.hasReply,
      at: c.hasReply ? c.repliedAt : null,
    ),
    DisputeTimelineEntry(
      key: 'decision',
      title: dec != null
          ? 'Karar verildi'
          : (c.isResolved ? disputeStatusLabel(c.status) : 'Karar bekleniyor'),
      body: dec != null
          ? '${dec.label}${note.isEmpty ? '' : ' $note'}'
          : (c.isResolved
              ? ((c.decisionNote ?? '').trim().isNotEmpty
                  ? c.decisionNote!.trim()
                  : 'İtiraz kapatıldı.')
              : 'Destek ekibi belgeleri inceliyor.'),
      done: dec != null || c.isResolved,
      at: dec?.createdAt ?? (c.isResolved ? c.resolvedAt : null),
    ),
  ];
}
