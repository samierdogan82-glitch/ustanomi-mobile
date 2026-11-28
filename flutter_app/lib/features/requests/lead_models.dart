/// A customer's service request ("talep") as returned by `api/leads.php`.
class Lead {
  const Lead({
    required this.leadId,
    required this.serviceTitle,
    required this.category,
    required this.city,
    required this.details,
    required this.urgency,
    required this.state,
    this.ownerCustomerId = 0,
    this.assignedProUserId,
    this.assignedJobId,
    this.contactPhone = '',
  });

  final int leadId;
  final String serviceTitle;
  final String category;
  final String city;
  final String details;
  final String urgency;
  final String state; // DRAFT, OPEN_FOR_OFFERS, ...
  final int ownerCustomerId;
  final int? assignedProUserId;
  final String? assignedJobId;

  /// Masked for pros until the job is assigned (`contactPhoneMaskedOrFull`).
  final String contactPhone;

  bool get isOpen => state == 'OPEN_FOR_OFFERS';
  bool isAssignedTo(int proUserId) =>
      assignedProUserId != null && assignedProUserId == proUserId;

  factory Lead.fromJson(Map<String, Object?> j) => Lead(
        leadId: int.tryParse('${j['leadId'] ?? j['lead_id'] ?? 0}') ?? 0,
        serviceTitle: '${j['serviceTitle'] ?? j['service_title'] ?? ''}',
        category: '${j['category'] ?? ''}',
        city: '${j['city'] ?? ''}',
        details: '${j['details'] ?? ''}',
        urgency: '${j['urgency'] ?? ''}',
        state: '${j['state'] ?? 'OPEN_FOR_OFFERS'}',
        ownerCustomerId: int.tryParse('${j['ownerCustomerId'] ?? 0}') ?? 0,
        assignedProUserId: int.tryParse('${j['assignedProUserId'] ?? ''}'),
        assignedJobId: j['assignedJobId']?.toString(),
        contactPhone: '${j['contactPhoneMaskedOrFull'] ?? ''}',
      );

  String get stateLabel => switch (state) {
        'DRAFT' => 'Taslak',
        'OPEN_FOR_OFFERS' => 'Teklif bekleniyor',
        'OFFER_ACCEPTED' || 'ASSIGNED' => 'Usta atandı',
        'COMPLETED' => 'Tamamlandı',
        'CANCELLED' => 'İptal',
        _ => state,
      };
}

/// What the form sends; validation mirrors the backend rules.
class LeadDraft {
  const LeadDraft({
    required this.serviceTitle,
    required this.category,
    required this.city,
    required this.details,
    required this.urgency,
  });

  final String serviceTitle;
  final String category;
  final String city;
  final String details;
  final String urgency;

  static const int minTitle = 4;
  static const int minDetails = 10;
  static const int maxDetails = 2500;

  /// Field -> message; empty when valid.
  Map<String, String> validate() => <String, String>{
        if (serviceTitle.trim().length < minTitle)
          'title': 'Başlık en az $minTitle karakter olmalı.',
        if (details.trim().length < minDetails)
          'details': 'Biraz daha ayrıntı yazın (en az $minDetails karakter).',
        if (details.trim().length > maxDetails)
          'details': 'En fazla $maxDetails karakter.',
        if (category.isEmpty) 'category': 'Bir kategori seçin.',
        if (city.isEmpty) 'city': 'Şehir seçin.',
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'serviceTitle': serviceTitle.trim(),
        'category': category,
        'city': city,
        'details': details.trim(),
        'urgency': urgency,
        'publishImmediately': true,
      };
}

const List<String> kLeadCategories = <String>[
  'Elektrik',
  'Tesisat',
  'Boya & Badana',
  'Mobilya Montaj',
  'Temizlik',
  'Klima & Kombi',
  'Nakliyat',
  'Genel Tadilat',
];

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

const List<String> kLeadCities = <String>[
  'İstanbul',
  'Ankara',
  'İzmir',
  'Bursa',
  'Antalya',
  'Kocaeli',
  'Konya',
  'Adana',
  'Gaziantep',
  'Kayseri',
];
