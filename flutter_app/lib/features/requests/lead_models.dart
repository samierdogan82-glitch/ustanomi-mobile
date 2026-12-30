import '../../core/areas.dart';
import '../../core/ustanomi_domain.dart';
import '../../core/professions.dart';
import '../messages/messages_models.dart' show parseServerTime;

/// A customer's service request ("talep") as returned by `api/leads.php`.
class Lead {
  const Lead({
    required this.leadId,
    required this.serviceTitle,
    required this.category,
    required this.city,
    this.district = '',
    this.serviceLocation = 'CUSTOMER',
    this.visitKind = 'START',
    this.slotStart,
    this.slotEnd,
    this.budgetKurus,
    required this.details,
    required this.urgency,
    required this.state,
    this.ownerCustomerId = 0,
    this.assignedProUserId,
    this.assignedJobId,
    this.contactPhone = '',
    this.photos = const <String>[],
    this.createdAt,
    this.expiresAt,
    this.cancelledAt,
    this.targetProUserId,
    this.targetProHandle,
    this.sourceTalentPostId,
    this.offersCount = 0,
  });

  /// Live offers on the lead (waiting or accepted), for the customer's list.
  final int offersCount;

  final int leadId;
  final String serviceTitle;
  final String category;
  final String city;
  final String district;
  final String serviceLocation;
  final String visitKind;
  final int? slotStart;
  final int? slotEnd;
  final int? budgetKurus;
  final String details;
  final String urgency;
  final String state; // DRAFT, OPEN_FOR_OFFERS, ...
  final int ownerCustomerId;
  final int? assignedProUserId;
  final String? assignedJobId;

  /// Masked for pros until the job is assigned (`contactPhoneMaskedOrFull`).
  final String contactPhone;

  /// Public URLs (or, in demo mode, local paths) of the 1-5 photos.
  final List<String> photos;
  final DateTime? createdAt;

  /// Open leads close automatically at this time (server: created + 14 days).
  final DateTime? expiresAt;
  final DateTime? cancelledAt;

  /// Direct hire ("Teklif al" on a video or profile): the one pro this lead
  /// was addressed to; null means open to every verified pro.
  final int? targetProUserId;

  /// Handle of [targetProUserId] without '@' (server `targetProHandle`).
  final String? targetProHandle;

  /// The video the request started from, when it did (`sourceTalentPostId`).
  final int? sourceTalentPostId;

  String get summary {
    final String area = district.isEmpty ? city : '$district / $city';
    final StringBuffer text = StringBuffer('$category · $area · $urgency');
    if (slotStart != null && slotEnd != null) {
      final DateTime from = turkeyClock(slotStart!);
      final DateTime to = turkeyClock(slotEnd!);
      final endDay = visitDay(from) == visitDay(to) ? '' : '${visitDay(to)} · ';
      final kind = visitKind == 'SURVEY' ? 'Keşif' : 'İş başlangıcı';
      final place =
          serviceLocation == 'WORKSHOP' ? 'Usta atölyesi' : 'Müşteri adresi';
      text.write(
          '\n$kind · $place\n${visitDay(from)} · ${visitHour(from)}–$endDay${visitHour(to)} (TSİ)');
    }
    if (budgetKurus != null) {
      text.write(
          '\nBütçe · ${UstanomiDomain.formatMoneyFromKurus(budgetKurus!)}');
    }
    return text.toString();
  }

  static const int maxPhotos = 5;

  bool get isTargeted => targetProUserId != null && targetProUserId! > 0;
  bool isTargetedTo(int proUserId) =>
      isTargeted && targetProUserId == proUserId;

  /// "@handle" or, when the server sent no handle, a neutral label.
  String get targetLabel => (targetProHandle ?? '').isEmpty
      ? 'Doğrudan talep'
      : 'Doğrudan: @${targetProHandle!}';

  /// Server state, or EXPIRED when an open lead's deadline has passed and the
  /// list has not been reloaded yet.
  String effectiveState([DateTime? now]) {
    if (state == 'OPEN_FOR_OFFERS' &&
        expiresAt != null &&
        !expiresAt!.isAfter(now ?? DateTime.now())) {
      return 'EXPIRED';
    }
    return state;
  }

  bool get isOpen => effectiveState() == 'OPEN_FOR_OFFERS';
  bool get isCancelled => state == 'CANCELLED';
  bool get isExpired => effectiveState() == 'EXPIRED';

  /// The owner may cancel while the lead is open and nothing was accepted.
  bool get canCancel => isOpen;
  bool get canAddPhotos => isOpen && photos.length < maxPhotos;
  bool isAssignedTo(int proUserId) =>
      assignedProUserId != null && assignedProUserId == proUserId;

  factory Lead.fromJson(Map<String, Object?> j) => Lead(
        leadId: int.tryParse('${j['leadId'] ?? j['lead_id'] ?? 0}') ?? 0,
        serviceTitle: '${j['serviceTitle'] ?? j['service_title'] ?? ''}',
        category: '${j['category'] ?? ''}'.replaceAll('&amp;', '&'),
        city: '${j['city'] ?? ''}',
        district: '${j['district'] ?? ''}',
        serviceLocation:
            j['serviceLocation'] == 'WORKSHOP' ? 'WORKSHOP' : 'CUSTOMER',
        visitKind: j['visitKind'] == 'SURVEY' ? 'SURVEY' : 'START',
        slotStart: j['slotStart'] as int?,
        slotEnd: j['slotEnd'] as int?,
        budgetKurus: j['budgetKurus'] as int?,
        details: '${j['details'] ?? ''}',
        urgency: '${j['urgency'] ?? ''}',
        state: '${j['state'] ?? 'OPEN_FOR_OFFERS'}',
        ownerCustomerId: int.tryParse('${j['ownerCustomerId'] ?? 0}') ?? 0,
        assignedProUserId: int.tryParse('${j['assignedProUserId'] ?? ''}'),
        assignedJobId: j['assignedJobId']?.toString(),
        contactPhone: '${j['contactPhoneMaskedOrFull'] ?? ''}',
        photos: j['photos'] is List
            ? (j['photos']! as List)
                .map((Object? p) => '${p ?? ''}')
                .where((String p) => p.isNotEmpty)
                .toList(growable: false)
            : const <String>[],
        createdAt: _time(j['createdAt']),
        expiresAt: _time(j['expiresAt']),
        cancelledAt: _time(j['cancelledAt']),
        targetProUserId: _positive(j['targetProUserId']),
        targetProHandle: _handle(j['targetProHandle']),
        sourceTalentPostId: _positive(j['sourceTalentPostId']),
        offersCount: int.tryParse('${j['offersCount'] ?? 0}') ?? 0,
      );

  static int? _positive(Object? v) {
    final int? n = int.tryParse('${v ?? ''}');
    return n != null && n > 0 ? n : null;
  }

  static String? _handle(Object? v) {
    final String h = '${v ?? ''}'.trim().replaceFirst('@', '');
    return h.isEmpty ? null : h;
  }

  static DateTime? _time(Object? v) =>
      v == null || '$v'.trim().isEmpty ? null : parseServerTime(v);

  Lead copyWith({
    String? state,
    List<String>? photos,
    DateTime? cancelledAt,
  }) =>
      Lead(
        leadId: leadId,
        serviceTitle: serviceTitle,
        category: category,
        city: city,
        district: district,
        serviceLocation: serviceLocation,
        visitKind: visitKind,
        slotStart: slotStart,
        slotEnd: slotEnd,
        budgetKurus: budgetKurus,
        details: details,
        urgency: urgency,
        state: state ?? this.state,
        ownerCustomerId: ownerCustomerId,
        assignedProUserId: assignedProUserId,
        assignedJobId: assignedJobId,
        contactPhone: contactPhone,
        photos: photos ?? this.photos,
        createdAt: createdAt,
        expiresAt: expiresAt,
        cancelledAt: cancelledAt ?? this.cancelledAt,
        targetProUserId: targetProUserId,
        targetProHandle: targetProHandle,
        sourceTalentPostId: sourceTalentPostId,
        offersCount: offersCount,
      );

  String get stateLabel => switch (effectiveState()) {
        'DRAFT' => 'Taslak',
        'OPEN_FOR_OFFERS' => 'Teklif bekleniyor',
        'OFFER_ACCEPTED' || 'ASSIGNED' => 'Uzman atandı',
        'IN_PROGRESS' => 'Devam ediyor',
        'COMPLETED' => 'Tamamlandı',
        'CANCELLED' => 'İptal edildi',
        'EXPIRED' => 'Süresi doldu',
        _ => state,
      };
}

/// What the form sends; validation mirrors the backend rules.
class LeadDraft {
  const LeadDraft({
    required this.serviceTitle,
    required this.category,
    required this.city,
    this.district = '',
    this.serviceLocation = 'CUSTOMER',
    this.visitKind = 'START',
    this.slotStart,
    this.slotEnd,
    this.budgetKurus,
    required this.details,
    required this.urgency,
    this.targetProUserId,
    this.targetProHandle,
    this.sourceTalentPostId,
    this.clientRequestId,
    this.privateAddress = '',
  });

  /// Retry key (leads.php clientRequestId): a timeout + retry never opens
  /// two leads and never notifies the pro twice.
  final String? clientRequestId;
  final String privateAddress;

  final String serviceTitle;
  final String category;
  final String city;
  final String district;
  final String serviceLocation;
  final String visitKind;
  final int? slotStart;
  final int? slotEnd;
  final int? budgetKurus;
  final String details;
  final String urgency;

  /// Direct hire: send the lead to this pro only (`targetProUserId`), noting
  /// the video it came from (`sourceTalentPostId`). The handle is kept for
  /// the demo repository and the UI; the server looks it up itself.
  final int? targetProUserId;
  final String? targetProHandle;
  final int? sourceTalentPostId;

  bool get isTargeted => targetProUserId != null && targetProUserId! > 0;

  static const int minTitle = 4;
  static const int minDetails = 10;
  static const int maxDetails = 2500;
  static const int maxSlotDurationSeconds = 30 * 86400;

  /// Field -> message; empty when valid.
  Map<String, String> validate() => <String, String>{
        if (serviceTitle.trim().length < minTitle)
          'title': 'Başlık en az $minTitle karakter olmalı.',
        if (details.trim().length < minDetails)
          'details': 'Biraz daha ayrıntı yazın (en az $minDetails karakter).',
        if (details.trim().length > maxDetails)
          'details': 'En fazla $maxDetails karakter.',
        if (category.isEmpty) 'category': 'Bir kategori seçin.',
        if (!kLeadCities.contains(city)) 'city': 'Şehir seçin.',
        if (district.trim().length < 2 ||
            (districtsOf(city).isNotEmpty &&
                !districtsOf(city).contains(district.trim())))
          'district': 'Şehre ait bir ilçe seçin.',
        if (slotStart == null ||
            slotEnd == null ||
            slotStart! <= DateTime.now().millisecondsSinceEpoch ~/ 1000 ||
            slotEnd! <= slotStart!)
          'slot': 'Gelecekte bir başlangıç ve daha sonraki bir bitiş seçin.'
        else if (slotEnd! - slotStart! > maxSlotDurationSeconds)
          'slot': 'Randevu süresi en fazla 30 gün olabilir.',
        if (!const ['CUSTOMER', 'WORKSHOP'].contains(serviceLocation) ||
            !const ['START', 'SURVEY'].contains(visitKind))
          'slot': 'Hizmet yeri ve randevu türünü seçin.',
        if (serviceLocation == 'CUSTOMER' &&
            (privateAddress.trim().length < 8 ||
                privateAddress.trim().length > 360))
          'address': 'Hizmet adresini 8–360 karakterle yazın.',
        if (budgetKurus != null &&
            (budgetKurus! <= 0 || budgetKurus! > 1000000000))
          'budget': '0 TL üzerinde, en fazla 10.000.000 TL girin.',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'serviceTitle': serviceTitle.trim(),
        'category': category,
        'city': city,
        'district': district.trim(),
        'slotStart': slotStart,
        'slotEnd': slotEnd,
        'serviceLocation': serviceLocation,
        'visitKind': visitKind,
        if (serviceLocation == 'CUSTOMER')
          'privateAddress': privateAddress.trim(),
        if (budgetKurus != null) 'budgetKurus': budgetKurus,
        'details': details.trim(),
        'urgency': urgency,
        'publishImmediately': true,
        if (clientRequestId != null) 'clientRequestId': clientRequestId,
        if (isTargeted) 'targetProUserId': targetProUserId,
        if (isTargeted && sourceTalentPostId != null)
          'sourceTalentPostId': sourceTalentPostId,
      };
}

DateTime turkeyClock(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
        .add(const Duration(hours: 3));

String _two(int n) => n.toString().padLeft(2, '0');
String visitDay(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
String visitHour(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

int? visitEpoch(String day, String hour) {
  final RegExpMatch? m = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4}) (\d{2}):(\d{2})$')
      .firstMatch('$day $hour');
  if (m == null) return null;
  int n(int i) => int.parse(m[i]!);
  final DateTime d = DateTime.utc(n(3), n(2), n(1), n(4), n(5));
  if (visitDay(d) != day || visitHour(d) != hour) return null;
  return d.subtract(const Duration(hours: 3)).millisecondsSinceEpoch ~/ 1000;
}

int? parseBudget(String value) {
  final String input = value.trim();
  if (input.isEmpty) return null;
  final RegExpMatch? m =
      RegExp(r'^(\d{1,8})(?:[,.](\d{1,2}))?$').firstMatch(input);
  if (m == null) return -1;
  return int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
}

/// Request categories: every profession (`core/professions.dart`).
final List<String> kLeadCategories = kAllProfessions;

const List<String> kLeadUrgencies = <String>[
  'Acil (Bugün)',
  'Bu Hafta İçinde',
  'Esnek'
];

/// Short labels so the segmented control fits on narrow phones;
/// the long values above are what the backend stores.
const Map<String, String> kUrgencyShortLabels = <String, String>{
  'Acil (Bugün)': 'Bugün',
  'Bu Hafta İçinde': 'Bu hafta',
  'Esnek': 'Esnek',
};

/// Cities a request/profile may name: all 81 provinces, popular ten first
/// (`core/areas.dart`).
const List<String> kLeadCities = kTurkeyCities;
