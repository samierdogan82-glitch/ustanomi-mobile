import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'lead_models.dart';

const String kLeadsPath = String.fromEnvironment('USTANOMI_LEADS_PATH',
    defaultValue: '/api/leads.php');

abstract interface class LeadsRepository {
  Future<List<Lead>> myLeads();
  Future<Lead> create(LeadDraft draft);

  /// Pro side: open leads plus the ones assigned to this pro
  /// (`leads.php` decides by the session's role).
  Future<List<Lead>> proLeads();
}

class ApiLeadsRepository implements LeadsRepository {
  ApiLeadsRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Lead>> myLeads() async {
    final Object? r = await _api.get(kLeadsPath);
    final Object? list = r is Map ? r['leads'] : r;
    if (list is! List) return const <Lead>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            Lead.fromJson(m.cast<String, Object?>()))
        .toList(growable: false);
  }

  @override
  Future<List<Lead>> proLeads() => myLeads();

  @override
  Future<Lead> create(LeadDraft draft) async {
    final Object? r = await _api.post(kLeadsPath, draft.toJson());
    final Object? lead = r is Map ? r['lead'] : null;
    if (lead is! Map) throw ApiException('Talep oluşturulamadı.');
    return Lead.fromJson(lead.cast<String, Object?>());
  }
}

/// In-memory leads for demo mode.
class DemoLeadsRepository implements LeadsRepository {
  final List<Lead> _leads = <Lead>[
    const Lead(
      leadId: 1,
      serviceTitle: 'Sigorta panosu yenileme',
      category: 'Elektrik',
      city: 'İstanbul',
      details: 'Eski tip sigortalar otomatiğe çevrilecek, 3+1 daire.',
      urgency: 'Bu Hafta İçinde',
      state: 'OPEN_FOR_OFFERS',
    ),
  ];

  @override
  Future<List<Lead>> myLeads() async =>
      List<Lead>.unmodifiable(_leads.reversed);

  @override
  Future<List<Lead>> proLeads() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return const <Lead>[
      Lead(
        leadId: 101,
        serviceTitle: 'Banyo bataryası değişimi',
        category: 'Tesisat',
        city: 'İstanbul',
        details: 'İki banyo, bataryalar hazır; sadece montaj.',
        urgency: 'Acil (Bugün)',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 7,
        contactPhone: '***4567',
      ),
      Lead(
        leadId: 102,
        serviceTitle: 'Salon avize montajı',
        category: 'Elektrik',
        city: 'İstanbul',
        details: '3 metre tavan, iki avize.',
        urgency: 'Bu Hafta İçinde',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 8,
        contactPhone: '***8821',
      ),
      Lead(
        leadId: 103,
        serviceTitle: 'Kombi bakımı',
        category: 'Klima & Kombi',
        city: 'Ankara',
        details: 'Yıllık bakım, petek temizliği dahil.',
        urgency: 'Esnek',
        state: 'OFFER_ACCEPTED',
        ownerCustomerId: 9,
        assignedProUserId: 2,
        assignedJobId: 'JOB-103',
        contactPhone: '+90 312 000 00 00',
      ),
    ];
  }

  @override
  Future<Lead> create(LeadDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Lead lead = Lead(
      leadId: _leads.length + 1,
      serviceTitle: draft.serviceTitle.trim(),
      category: draft.category,
      city: draft.city,
      details: draft.details.trim(),
      urgency: draft.urgency,
      state: 'OPEN_FOR_OFFERS',
    );
    _leads.add(lead);
    return lead;
  }
}

final Provider<LeadsRepository> leadsRepositoryProvider =
    Provider<LeadsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiLeadsRepository(api) : DemoLeadsRepository();
});

/// The signed-in customer's requests, newest first.
class LeadsController extends AsyncNotifier<List<Lead>> {
  @override
  Future<List<Lead>> build() => ref.watch(leadsRepositoryProvider).myLeads();

  /// Creates the request and puts it at the top of the list; rethrows so the form can show the error.
  Future<Lead> create(LeadDraft draft) async {
    final Lead lead = await ref.read(leadsRepositoryProvider).create(draft);
    final List<Lead> current = state.value ?? const <Lead>[];
    state = AsyncData<List<Lead>>(
        <Lead>[lead, ...current.where((Lead l) => l.leadId != lead.leadId)]);
    return lead;
  }

  /// After an offer is accepted: show the new state at once, then (when a
  /// server is configured) reload so the list matches the backend.
  Future<void> markOfferAccepted(int leadId) async {
    final List<Lead> current = state.value ?? const <Lead>[];
    state = AsyncData<List<Lead>>(<Lead>[
      for (final Lead l in current)
        l.leadId == leadId
            ? Lead(
                leadId: l.leadId,
                serviceTitle: l.serviceTitle,
                category: l.category,
                city: l.city,
                details: l.details,
                urgency: l.urgency,
                state: 'OFFER_ACCEPTED',
              )
            : l,
    ]);
    if (ref.read(leadsRepositoryProvider) is! DemoLeadsRepository) {
      await refresh();
    }
  }

  Future<void> refresh() async {
    state = const AsyncLoading<List<Lead>>();
    state = await AsyncValue.guard(
        () => ref.read(leadsRepositoryProvider).myLeads());
  }
}

final AsyncNotifierProvider<LeadsController, List<Lead>> leadsProvider =
    AsyncNotifierProvider<LeadsController, List<Lead>>(LeadsController.new);

/// Pro mode: open leads and the pro's assigned jobs.
class ProLeadsController extends AsyncNotifier<List<Lead>> {
  @override
  Future<List<Lead>> build() => ref.watch(leadsRepositoryProvider).proLeads();

  Future<void> refresh() async {
    state = const AsyncLoading<List<Lead>>();
    state = await AsyncValue.guard(
        () => ref.read(leadsRepositoryProvider).proLeads());
  }
}

final AsyncNotifierProvider<ProLeadsController, List<Lead>> proLeadsProvider =
    AsyncNotifierProvider<ProLeadsController, List<Lead>>(
        ProLeadsController.new);
