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
    required this.title,
    required this.description,
    required this.amountKurus,
    required this.escrowStatus,
    this.createdAt,
  });

  final int id;
  final String requestCode;
  final int customerId;
  final int? masterId;
  final String category;
  final String city;
  final String district;
  final String title;
  final String description;
  final int amountKurus; // agreed_amount_cents is kuruş
  final String escrowStatus;
  final DateTime? createdAt;

  factory EscrowJob.fromJson(Map<String, Object?> j) => EscrowJob(
        id: int.tryParse('${j['id'] ?? 0}') ?? 0,
        requestCode: '${j['request_code'] ?? j['requestCode'] ?? ''}',
        customerId: int.tryParse('${j['customer_id'] ?? 0}') ?? 0,
        masterId: int.tryParse('${j['master_id'] ?? ''}'),
        category: '${j['category'] ?? ''}',
        city: '${j['city'] ?? ''}',
        district: '${j['district'] ?? ''}',
        title: '${j['title'] ?? ''}',
        description: '${j['description'] ?? ''}',
        amountKurus: int.tryParse('${j['agreed_amount_cents'] ?? 0}') ?? 0,
        escrowStatus: '${j['escrow_status'] ?? 'PENDING_PAYMENT'}',
        createdAt: DateTime.tryParse('${j['created_at'] ?? ''}'),
      );

  EscrowJob withStatus(String status) => EscrowJob(
        id: id,
        requestCode: requestCode,
        customerId: customerId,
        masterId: masterId,
        category: category,
        city: city,
        district: district,
        title: title,
        description: description,
        amountKurus: amountKurus,
        escrowStatus: status,
        createdAt: createdAt,
      );

  String get statusLabel => escrowStatusLabel(escrowStatus);
  bool get isFinal =>
      escrowStatus == 'CUSTOMER_APPROVED_RELEASED' ||
      escrowStatus == 'REFUNDED';
}

String escrowStatusLabel(String status) => switch (status) {
      'PENDING_PAYMENT' => 'Ödeme bekleniyor',
      'FUNDS_HELD_IN_POOL' => 'Güvenli havuzda',
      'WORK_IN_PROGRESS' => 'İş devam ediyor',
      'CUSTOMER_APPROVED_RELEASED' => 'Ödeme serbest bırakıldı',
      'DISPUTED' => 'İtiraz edildi',
      'REFUNDED' => 'İade edildi',
      _ => status,
    };

/// A transition the viewer may trigger on a job.
enum JobAction {
  start('WORK_IN_PROGRESS', 'İşe başla'),
  approve('CUSTOMER_APPROVED_RELEASED', 'İşi onayla, ödemeyi serbest bırak'),
  dispute('DISPUTED', 'Sorun bildir');

  const JobAction(this.nextStatus, this.label);
  final String nextStatus;
  final String label;
}

/// Mirrors `escrow_actions_for()` on the server: the pro starts the work,
/// the customer releases the money or disputes; refunds are admin-only.
List<JobAction> jobActionsFor(String status, {required bool isPro}) {
  if (isPro) {
    return status == 'FUNDS_HELD_IN_POOL'
        ? const <JobAction>[JobAction.start]
        : const <JobAction>[];
  }
  return switch (status) {
    'WORK_IN_PROGRESS' => const <JobAction>[
        JobAction.approve,
        JobAction.dispute
      ],
    'DISPUTED' => const <JobAction>[JobAction.approve],
    _ => const <JobAction>[],
  };
}
