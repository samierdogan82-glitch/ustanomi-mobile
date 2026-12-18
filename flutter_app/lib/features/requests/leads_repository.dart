import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'lead_models.dart';

const String kLeadsPath = String.fromEnvironment('USTANOMI_LEADS_PATH',
    defaultValue: '/api/leads.php');

/// `upload_document.php` with `doc_category=LEAD_PHOTO` + `lead_id`.
const String kLeadPhotoUploadPath = String.fromEnvironment(
    'USTANOMI_UPLOAD_DOCUMENT_PATH',
    defaultValue: '/api/upload_document.php');

abstract interface class LeadsRepository {
  Future<List<Lead>> myLeads();
  Future<Lead> create(LeadDraft draft);

  /// Owner closes an open lead (`action=cancel`); returns the updated lead.
  Future<Lead> cancel(int leadId);

  /// Attaches one photo to the owner's open lead; returns its public URL.
  Future<String> uploadPhoto(int leadId, String filePath);

  /// Pro side: open leads plus the ones assigned to this pro
  /// (`leads.php` decides by the session's role).
  Future<List<Lead>> proLeads();
}

class ApiLeadsRepository implements LeadsRepository {
  ApiLeadsRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Lead>> myLeads() => _list(const <String, Object?>{'mine': 1});

  /// `?mine=1`: my own requests whatever my role (a customer who became a
  /// pro still owns them); without it a pro gets the market.
  Future<List<Lead>> _list(Map<String, Object?> query) async {
    final Object? r = await _api.get(kLeadsPath, query: query);
    final Object? list = r is Map ? r['leads'] : r;
    if (list is! List) return const <Lead>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            Lead.fromJson(m.cast<String, Object?>()))
        .toList(growable: false);
  }

  @override
  Future<List<Lead>> proLeads() => _list(const <String, Object?>{});

  @override
  Future<Lead> create(LeadDraft draft) async {
    final Object? r = await _api.post(kLeadsPath, draft.toJson());
    final Object? lead = r is Map ? r['lead'] : null;
    if (lead is! Map) throw ApiException('Talep oluşturulamadı.');
    return Lead.fromJson(lead.cast<String, Object?>());
  }

  @override
  Future<Lead> cancel(int leadId) async {
    final Object? r = await _api.post(
        kLeadsPath, <String, Object?>{'action': 'cancel', 'leadId': leadId});
    final Object? lead = r is Map ? r['lead'] : null;
    if (lead is! Map) throw ApiException('Talep iptal edilemedi.');
    return Lead.fromJson(lead.cast<String, Object?>());
  }

  @override
  Future<String> uploadPhoto(int leadId, String filePath) async {
    final Object? r = await _api.upload(
      kLeadPhotoUploadPath,
      fileField: 'document',
      filePath: filePath,
      fields: <String, Object?>{
        'doc_category': 'LEAD_PHOTO',
        'lead_id': leadId
      },
    );
    final String url = r is Map ? '${r['url'] ?? ''}' : '';
    if (url.isEmpty) throw ApiException('Fotoğraf yüklenemedi.');
    return url;
  }
}

/// User id the demo 555 pro signs in with (DemoAuthRepository.verify).
const int kDemoProUserId = 2;

/// In-memory leads for demo mode. [viewerProUserId] is who "the pro" is when
/// the same device switches to the usta panel: leads the customer addressed
/// to that id show up there with the "Sana özel" badge.
class DemoLeadsRepository implements LeadsRepository {
  DemoLeadsRepository({this.viewerProUserId = kDemoProUserId});
  final int viewerProUserId;

  final List<Lead> _leads = <Lead>[
    const Lead(
      leadId: 1,
      serviceTitle: 'Sigorta panosu yenileme',
      category: 'Elektrik',
      city: 'İstanbul',
      details: 'Eski tip sigortalar otomatiğe çevrilecek, 3+1 daire.',
      urgency: 'Bu Hafta İçinde',
      state: 'OPEN_FOR_OFFERS',
      // DemoOffersRepository always answers with three offers.
      offersCount: 3,
    ),
  ];

  @override
  Future<List<Lead>> myLeads() async =>
      List<Lead>.unmodifiable(_leads.reversed);

  @override
  Future<List<Lead>> proLeads() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // Direct-hire leads created on this device for the demo pro come first,
    // like the server (ORDER BY created_at DESC).
    final List<Lead> targeted = _leads.reversed
        .where((Lead l) => l.isOpen && l.isTargetedTo(viewerProUserId))
        .toList(growable: false);
    return <Lead>[...targeted, ..._demoProLeads];
  }

  static const List<Lead> _demoProLeads = <Lead>[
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
      category: 'Klima & İklimlendirme',
      city: 'Konya',
      district: 'Meram',
      details: 'Yıllık bakım, petek temizliği dahil.',
      urgency: 'Esnek',
      state: 'OFFER_ACCEPTED',
      ownerCustomerId: 9,
      assignedProUserId: 2,
      assignedJobId: 'JOB-103',
      contactPhone: '+90 312 000 00 00',
    ),
  ];

  @override
  Future<Lead> create(LeadDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final DateTime now = DateTime.now();
    final Lead lead = Lead(
      leadId: _leads.length + 1,
      serviceTitle: draft.serviceTitle.trim(),
      category: draft.category,
      city: draft.city,
      district: draft.district.trim(),
      slotStart: draft.slotStart,
      slotEnd: draft.slotEnd,
      serviceLocation: draft.serviceLocation,
      visitKind: draft.visitKind,
      budgetKurus: draft.budgetKurus,
      details: draft.details.trim(),
      urgency: draft.urgency,
      state: 'OPEN_FOR_OFFERS',
      createdAt: now,
      expiresAt: now.add(const Duration(days: 14)),
      targetProUserId: draft.isTargeted ? draft.targetProUserId : null,
      targetProHandle: draft.isTargeted ? draft.targetProHandle : null,
      sourceTalentPostId: draft.isTargeted ? draft.sourceTalentPostId : null,
    );
    _leads.add(lead);
    return lead;
  }

  @override
  Future<Lead> cancel(int leadId) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final int i = _leads.indexWhere((Lead l) => l.leadId == leadId);
    if (i < 0) throw ApiException('Talep bulunamadı.', statusCode: 404);
    if (!_leads[i].canCancel) {
      throw ApiException('Bu talep artık iptal edilemez.',
          statusCode: 409, errorCode: 'LEAD_NOT_OPEN');
    }
    _leads[i] =
        _leads[i].copyWith(state: 'CANCELLED', cancelledAt: DateTime.now());
    return _leads[i];
  }

  @override
  Future<String> uploadPhoto(int leadId, String filePath) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final int i = _leads.indexWhere((Lead l) => l.leadId == leadId);
    if (i < 0) throw ApiException('Talep bulunamadı.', statusCode: 404);
    if (!_leads[i].canAddPhotos) {
      throw ApiException(
          'Bir talebe en fazla ${Lead.maxPhotos} fotoğraf eklenebilir.',
          statusCode: 409,
          errorCode: 'LEAD_PHOTO_LIMIT');
    }
    _leads[i] =
        _leads[i].copyWith(photos: <String>[..._leads[i].photos, filePath]);
    return filePath;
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
    _replace(leadId, (Lead l) => l.copyWith(state: 'OFFER_ACCEPTED'));
    if (ref.read(leadsRepositoryProvider) is! DemoLeadsRepository) {
      await refresh();
    }
  }

  /// Cancels the lead on the server and shows the new state; rethrows so the
  /// screen can report 403/409.
  Future<Lead> cancel(int leadId) async {
    final Lead lead = await ref.read(leadsRepositoryProvider).cancel(leadId);
    _replace(leadId, (_) => lead);
    return lead;
  }

  /// Uploads [paths] one by one (the server takes one file per request) and
  /// returns how many succeeded; the lead's photo list grows as they land.
  /// Stops at the first failure and rethrows it after updating the list.
  Future<int> addPhotos(int leadId, List<String> paths) async {
    final LeadsRepository repo = ref.read(leadsRepositoryProvider);
    int done = 0;
    for (final String p in paths.take(Lead.maxPhotos)) {
      final String url = await repo.uploadPhoto(leadId, p);
      done++;
      _replace(
          leadId, (Lead l) => l.copyWith(photos: <String>[...l.photos, url]));
    }
    return done;
  }

  void _replace(int leadId, Lead Function(Lead l) update) {
    final List<Lead> current = state.value ?? const <Lead>[];
    state = AsyncData<List<Lead>>(<Lead>[
      for (final Lead l in current) l.leadId == leadId ? update(l) : l,
    ]);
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
