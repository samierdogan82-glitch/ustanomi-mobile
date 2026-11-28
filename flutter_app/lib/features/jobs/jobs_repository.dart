import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'job_models.dart';

const String kEscrowJobsPath = String.fromEnvironment('USTANOMI_JOBS_PATH',
    defaultValue: '/api/escrow_jobs.php');

abstract interface class JobsRepository {
  /// Jobs visible to the signed-in user (the server filters by role).
  Future<List<EscrowJob>> myJobs();

  /// `transition_escrow`; returns the status the server stored.
  Future<String> transition(int jobId, String nextStatus);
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

  @override
  Future<String> transition(int jobId, String nextStatus) async {
    final Object? r = await _api.post(kEscrowJobsPath, <String, Object?>{
      'action': 'transition_escrow',
      'request_id': jobId,
      'next_status': nextStatus,
    });
    final Object? s = r is Map ? r['escrow_status'] : null;
    if (s is! String || s.isEmpty) throw ApiException('Durum güncellenemedi.');
    return s;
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
    ),
  ];

  /// Same table as the server (`can_transition_escrow`).
  static const Map<String, List<String>> allowed = <String, List<String>>{
    'PENDING_PAYMENT': <String>['FUNDS_HELD_IN_POOL'],
    'FUNDS_HELD_IN_POOL': <String>['WORK_IN_PROGRESS', 'REFUNDED'],
    'WORK_IN_PROGRESS': <String>['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
    'DISPUTED': <String>['CUSTOMER_APPROVED_RELEASED', 'REFUNDED'],
  };

  @override
  Future<List<EscrowJob>> myJobs() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return List<EscrowJob>.unmodifiable(_jobs);
  }

  @override
  Future<String> transition(int jobId, String nextStatus) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final int i = _jobs.indexWhere((EscrowJob j) => j.id == jobId);
    if (i < 0) throw ApiException('İş kaydı bulunamadı.', statusCode: 403);
    final List<String> next =
        allowed[_jobs[i].escrowStatus] ?? const <String>[];
    if (!next.contains(nextStatus)) {
      throw ApiException('Geçersiz Güvenli Havuz durum geçişi.',
          statusCode: 403);
    }
    _jobs[i] = _jobs[i].withStatus(nextStatus);
    return nextStatus;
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

  /// Applies the transition and shows the stored status at once; rethrows so
  /// the screen can report the server's message.
  Future<void> apply(EscrowJob job, JobAction action) async {
    final String stored = await ref
        .read(jobsRepositoryProvider)
        .transition(job.id, action.nextStatus);
    final List<EscrowJob> current = state.value ?? const <EscrowJob>[];
    state = AsyncData<List<EscrowJob>>(<EscrowJob>[
      for (final EscrowJob j in current)
        j.id == job.id ? j.withStatus(stored) : j,
    ]);
  }
}

final AsyncNotifierProvider<JobsController, List<EscrowJob>> jobsProvider =
    AsyncNotifierProvider<JobsController, List<EscrowJob>>(JobsController.new);
