import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show IconData, Icons;

import '../../core/areas.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../../core/ustanomi_domain.dart';

const String kSearchMarketplacePath = String.fromEnvironment(
    'USTANOMI_SEARCH_PATH',
    defaultValue: '/api/search_marketplace.php');

/// Sort orders `search_marketplace.php` understands (`includes/marketplace.php`).
enum MarketplaceSort {
  trending('TRENDING', 'Trend', Icons.local_fire_department_rounded),
  rating('RATING_DESC', 'En yüksek puan', Icons.star_rounded),
  fastest('FASTEST_ETA', 'En hızlı', Icons.bolt_rounded),
  price('PRICE_ASC', 'En uygun fiyat', Icons.arrow_downward_rounded),
  priceDesc('PRICE_DESC', 'En yüksek fiyat', Icons.arrow_upward_rounded),
  mostHired('MOST_HIRED', 'En çok iş alan', Icons.handshake_rounded),
  mostLiked('MOST_LIKED', 'En çok beğenilen', Icons.favorite_rounded),
  newest('NEWEST', 'En yeni', Icons.new_releases_rounded);

  const MarketplaceSort(this.code, this.label, this.icon);
  final String code;
  final String label;
  final IconData icon;
}

/// "En az puan" chips in the filter sheet: (threshold, label).
const List<(double, String)> kMarketplaceMinRatings = <(double, String)>[
  (4.0, '4+'),
  (4.5, '4,5+'),
  (5.0, '5'),
];

/// "Yanıt süresi" chips: (minutes, label).
const List<(int, String)> kMarketplaceResponseTimes = <(int, String)>[
  (15, '15 dk içinde'),
  (60, '1 saat içinde'),
  (1440, 'Aynı gün'),
];

/// "Fiyat aralığı" presets: (min kuruş, max kuruş, label); null = open end.
const List<(int?, int?, String)> kMarketplacePriceBands =
    <(int?, int?, String)>[
  (null, 50000, '500 ₺ altı'),
  (50000, 200000, '500–2.000 ₺'),
  (200000, 1000000, '2.000–10.000 ₺'),
  (1000000, null, '10.000 ₺ üstü'),
];

/// How the pro delivers the work (`pro_social_profiles.work_mode`):
/// (code, label, icon). Asking for ONSITE or REMOTE also matches HYBRID pros.
const List<(String, String, IconData)> kMarketplaceWorkModes =
    <(String, String, IconData)>[
  ('ONSITE', 'Yerinde', Icons.home_work_rounded),
  ('REMOTE', 'Uzaktan', Icons.laptop_rounded),
  ('WORKSHOP', 'Atölyede', Icons.build_circle_rounded),
  ('HYBRID', 'Karma', Icons.sync_alt_rounded),
];

String workModeLabel(String code) {
  for (final (String, String, IconData) m in kMarketplaceWorkModes) {
    if (m.$1 == code) return m.$2;
  }
  return code;
}

/// "Garanti" chips: (months, label).
const List<(int, String)> kMarketplaceWarranties = <(int, String)>[
  (3, '3 ay+'),
  (6, '6 ay+'),
  (12, '1 yıl+'),
];

/// "En az değerlendirme" / "En az iş" chips: (count, label).
const List<(int, String)> kMarketplaceMinCounts = <(int, String)>[
  (5, '5+'),
  (10, '10+'),
  (50, '50+'),
];

/// "Katılım" chips: (days, label).
const List<(int, String)> kMarketplaceJoinedWindows = <(int, String)>[
  (7, 'Bu hafta'),
  (30, 'Bu ay'),
  (90, 'Son 3 ay'),
];

/// "İlan türü" chips: (code, label).
const List<(String, String)> kMarketplaceMediaTypes = <(String, String)>[
  ('VIDEO', 'Video'),
  ('PHOTO', 'Fotoğraf'),
];

/// Backend cluster codes shown as chips (`core/professions.dart`). `null` = all.
final List<(String?, String)> kMarketplaceClusters = <(String?, String)>[
  (null, 'Tümü'),
  for (final ProfessionCluster c in kProfessionClusters) (c.code, c.label),
];

/// One marketplace search: everything the server filters on.
class MarketplaceSearch {
  const MarketplaceSearch({
    this.query = '',
    this.cluster,
    this.profession,
    this.service,
    this.city,
    this.district,
    this.onlyOpen = false,
    this.onlyDuty = false,
    this.onlyKyc = false,
    this.onlyEfatura = false,
    this.minPriceKurus,
    this.maxPriceKurus,
    this.minRating,
    this.maxResponseMinutes,
    this.workMode,
    this.minWarrantyMonths,
    this.minRatingCount,
    this.minHires,
    this.mediaType,
    this.joinedWithinDays,
    this.sort = MarketplaceSort.trending,
  });

  final String query;

  /// Taxonomy (`core/professions.dart`): cluster code → profession label →
  /// service label. A profession implies its cluster; a service its profession.
  final String? cluster;
  final String? profession;
  final String? service;

  /// Area (`core/areas.dart`): null city = all of Türkiye.
  final String? city;
  final String? district;

  final bool onlyOpen;

  /// Only pros on 24/7 duty (`availability_mode = ON_DUTY_24_7`).
  final bool onlyDuty;
  final bool onlyKyc;

  /// Only pros who issue e-invoices (`users.efatura_badge`).
  final bool onlyEfatura;
  final int? minPriceKurus;
  final int? maxPriceKurus;

  /// Lowest `rating_avg` (0..5) a pro must have; `null` = no rating filter.
  final double? minRating;

  /// Longest acceptable `response_time_minutes`; `null` = any.
  final int? maxResponseMinutes;

  /// ONSITE / REMOTE / WORKSHOP / HYBRID (`kMarketplaceWorkModes`); null = any.
  final String? workMode;

  /// Shortest warranty the pro promises, in months; null = any.
  final int? minWarrantyMonths;

  /// Track record: at least this many visible reviews / finished jobs.
  final int? minRatingCount;
  final int? minHires;

  /// VIDEO / PHOTO posts only; null = both.
  final String? mediaType;

  /// Pros who joined within the last N days; null = any.
  final int? joinedWithinDays;
  final MarketplaceSort sort;

  Area get area => Area(city: city, district: district);

  bool get hasFilters => activeFilterCount > 0;

  /// How many filter groups are set (the badge on the "Filtre" chip). The
  /// taxonomy counts once however deep it goes, so does the area.
  int get activeFilterCount =>
      (cluster != null || profession != null || service != null ? 1 : 0) +
      ((city ?? '').isNotEmpty ? 1 : 0) +
      (onlyOpen ? 1 : 0) +
      (onlyDuty ? 1 : 0) +
      (onlyKyc ? 1 : 0) +
      (onlyEfatura ? 1 : 0) +
      (minPriceKurus != null || maxPriceKurus != null ? 1 : 0) +
      (minRating != null ? 1 : 0) +
      (maxResponseMinutes != null ? 1 : 0) +
      (workMode != null ? 1 : 0) +
      (minWarrantyMonths != null ? 1 : 0) +
      (minRatingCount != null || minHires != null ? 1 : 0) +
      (mediaType != null ? 1 : 0) +
      (joinedWithinDays != null ? 1 : 0);

  MarketplaceSearch copyWith({
    String? query,
    Object? cluster = _unset,
    Object? profession = _unset,
    Object? service = _unset,
    Object? city = _unset,
    Object? district = _unset,
    bool? onlyOpen,
    bool? onlyDuty,
    bool? onlyKyc,
    bool? onlyEfatura,
    Object? minPriceKurus = _unset,
    Object? maxPriceKurus = _unset,
    Object? minRating = _unset,
    Object? maxResponseMinutes = _unset,
    Object? workMode = _unset,
    Object? minWarrantyMonths = _unset,
    Object? minRatingCount = _unset,
    Object? minHires = _unset,
    Object? mediaType = _unset,
    Object? joinedWithinDays = _unset,
    MarketplaceSort? sort,
  }) =>
      MarketplaceSearch(
        query: query ?? this.query,
        cluster: cluster == _unset ? this.cluster : cluster as String?,
        profession:
            profession == _unset ? this.profession : profession as String?,
        service: service == _unset ? this.service : service as String?,
        city: city == _unset ? this.city : city as String?,
        district: district == _unset ? this.district : district as String?,
        onlyOpen: onlyOpen ?? this.onlyOpen,
        onlyDuty: onlyDuty ?? this.onlyDuty,
        onlyKyc: onlyKyc ?? this.onlyKyc,
        onlyEfatura: onlyEfatura ?? this.onlyEfatura,
        minPriceKurus: minPriceKurus == _unset
            ? this.minPriceKurus
            : minPriceKurus as int?,
        maxPriceKurus: maxPriceKurus == _unset
            ? this.maxPriceKurus
            : maxPriceKurus as int?,
        minRating: minRating == _unset ? this.minRating : minRating as double?,
        maxResponseMinutes: maxResponseMinutes == _unset
            ? this.maxResponseMinutes
            : maxResponseMinutes as int?,
        workMode: workMode == _unset ? this.workMode : workMode as String?,
        minWarrantyMonths: minWarrantyMonths == _unset
            ? this.minWarrantyMonths
            : minWarrantyMonths as int?,
        minRatingCount: minRatingCount == _unset
            ? this.minRatingCount
            : minRatingCount as int?,
        minHires: minHires == _unset ? this.minHires : minHires as int?,
        mediaType: mediaType == _unset ? this.mediaType : mediaType as String?,
        joinedWithinDays: joinedWithinDays == _unset
            ? this.joinedWithinDays
            : joinedWithinDays as int?,
        sort: sort ?? this.sort,
      );

  /// Picks a cluster; drops a profession/service that no longer belongs.
  MarketplaceSearch withCluster(String? code) => copyWith(
        cluster: code,
        profession: profession != null &&
                (code == null || clusterOfProfession(profession!) == code)
            ? profession
            : null,
        service: profession != null &&
                (code == null || clusterOfProfession(profession!) == code)
            ? service
            : null,
      );

  /// Picks a profession (null = whole cluster); its cluster follows.
  MarketplaceSearch withProfession(String? label) => copyWith(
        cluster: label == null ? cluster : clusterOfProfession(label),
        profession: label,
        service: label != null && servicesOf(label).contains(service)
            ? service
            : null,
      );

  /// Picks a service (null = whole profession).
  MarketplaceSearch withService(String? label) => copyWith(service: label);

  MarketplaceSearch withArea(Area a) => copyWith(
        city: a.isAll ? null : a.city,
        district: a.isAll || (a.district ?? '').isEmpty ? null : a.district,
      );

  /// GET parameters for `search_marketplace.php` (only what is set).
  Map<String, Object?> toQuery({int? limit, int? offset}) => <String, Object?>{
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (cluster != null) 'cluster': cluster,
        if (profession != null) 'profession': profession,
        if (service != null) 'service': service,
        if ((city ?? '').isNotEmpty) 'city': city,
        if ((city ?? '').isNotEmpty && (district ?? '').isNotEmpty)
          'district': district,
        if (onlyOpen) 'onlyOpen': '1',
        if (onlyDuty) 'onlyDuty': '1',
        if (onlyKyc) 'onlyKyc': '1',
        if (onlyEfatura) 'onlyEfatura': '1',
        if (minPriceKurus != null) 'minPriceTl': minPriceKurus! ~/ 100,
        if (maxPriceKurus != null) 'maxPriceTl': maxPriceKurus! ~/ 100,
        if (minRating != null) 'minRating': minRating,
        if (maxResponseMinutes != null)
          'maxResponseMinutes': maxResponseMinutes,
        if (workMode != null) 'workMode': workMode,
        if (minWarrantyMonths != null) 'minWarrantyMonths': minWarrantyMonths,
        if (minRatingCount != null) 'minRatingCount': minRatingCount,
        if (minHires != null) 'minHires': minHires,
        if (mediaType != null) 'mediaType': mediaType,
        if (joinedWithinDays != null) 'joinedWithinDays': joinedWithinDays,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
        'sortBy': sort.code,
        'currency': 'TRY',
      };

  /// Same search expressed for the offline domain filter (demo mode). Sorts
  /// the domain engine lacks (NEWEST, MOST_HIRED, PRICE_DESC) are applied by
  /// [DemoMarketplaceRepository] afterwards.
  MarketplaceFilterCriteria toCriteria() => MarketplaceFilterCriteria(
        query: query,
        category: profession,
        city: city,
        onlyOpenNow: onlyOpen,
        onlyVerifiedKyc: onlyKyc,
        minPriceKurus: minPriceKurus,
        maxPriceKurus: maxPriceKurus,
        minRating: minRating,
        // ONSITE/REMOTE also accept HYBRID on the server; the engine is exact,
        // so those two are matched in DemoMarketplaceRepository instead.
        workMode:
            workMode == 'WORKSHOP' || workMode == 'HYBRID' ? workMode : null,
        minWarrantyMonths: minWarrantyMonths,
        sortBy: switch (sort) {
          MarketplaceSort.price => 'PRICE_ASC',
          // Demo items have no response time; distance stands in for "fastest".
          MarketplaceSort.fastest => 'DISTANCE_ASC',
          MarketplaceSort.rating => 'RATING_DESC',
          MarketplaceSort.trending ||
          MarketplaceSort.priceDesc ||
          MarketplaceSort.mostHired ||
          MarketplaceSort.mostLiked ||
          MarketplaceSort.newest =>
            'TRENDING',
        },
      );

  @override
  bool operator ==(Object other) =>
      other is MarketplaceSearch &&
      other.query == query &&
      other.cluster == cluster &&
      other.profession == profession &&
      other.service == service &&
      other.city == city &&
      other.district == district &&
      other.onlyOpen == onlyOpen &&
      other.onlyDuty == onlyDuty &&
      other.onlyKyc == onlyKyc &&
      other.onlyEfatura == onlyEfatura &&
      other.minPriceKurus == minPriceKurus &&
      other.maxPriceKurus == maxPriceKurus &&
      other.minRating == minRating &&
      other.maxResponseMinutes == maxResponseMinutes &&
      other.workMode == workMode &&
      other.minWarrantyMonths == minWarrantyMonths &&
      other.minRatingCount == minRatingCount &&
      other.minHires == minHires &&
      other.mediaType == mediaType &&
      other.joinedWithinDays == joinedWithinDays &&
      other.sort == sort;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        query,
        cluster,
        profession,
        service,
        city,
        district,
        onlyOpen,
        onlyDuty,
        onlyKyc,
        onlyEfatura,
        minPriceKurus,
        maxPriceKurus,
        minRating,
        maxResponseMinutes,
        workMode,
        minWarrantyMonths,
        minRatingCount,
        minHires,
        mediaType,
        joinedWithinDays,
        sort,
      ]);
}

const Object _unset = Object();

/// A ready-made search on the Explore "Hızlı erişim" tab: one tap applies
/// [apply] on top of the current query and area.
class ExploreCollection {
  const ExploreCollection({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.hue,
    required this.apply,
  });
  final String code;
  final String title;
  final String subtitle;
  final IconData icon;
  final int hue;
  final MarketplaceSearch Function(MarketplaceSearch base) apply;
}

final List<ExploreCollection> kExploreCollections = <ExploreCollection>[
  ExploreCollection(
    code: 'URGENT',
    title: 'Acil & 7/24',
    subtitle: 'Şu an nöbetçi, hemen yola çıkan uzmanlar',
    icon: Icons.emergency_rounded,
    hue: 0,
    apply: (MarketplaceSearch b) =>
        b.copyWith(onlyDuty: true, sort: MarketplaceSort.fastest),
  ),
  ExploreCollection(
    code: 'TOP_RATED',
    title: 'En yüksek puan',
    subtitle: 'Müşterilerin 4,5 ve üzeri verdiği uzmanlar',
    icon: Icons.star_rounded,
    hue: 42,
    apply: (MarketplaceSearch b) =>
        b.copyWith(minRating: 4.5, sort: MarketplaceSort.rating),
  ),
  ExploreCollection(
    code: 'FAST',
    title: 'Hızlı yanıt',
    subtitle: '15 dakika içinde dönüş yapanlar',
    icon: Icons.bolt_rounded,
    hue: 200,
    apply: (MarketplaceSearch b) =>
        b.copyWith(maxResponseMinutes: 15, sort: MarketplaceSort.fastest),
  ),
  ExploreCollection(
    code: 'BUDGET',
    title: 'Bütçe dostu',
    subtitle: '500 ₺ altında başlayan hizmetler',
    icon: Icons.savings_rounded,
    hue: 150,
    apply: (MarketplaceSearch b) => b.copyWith(
        minPriceKurus: null, maxPriceKurus: 50000, sort: MarketplaceSort.price),
  ),
  ExploreCollection(
    code: 'TRUSTED',
    title: 'Onaylı & e-Fatura',
    subtitle: 'Kimliği doğrulanmış, fatura kesen uzmanlar',
    icon: Icons.verified_rounded,
    hue: 262,
    apply: (MarketplaceSearch b) =>
        b.copyWith(onlyKyc: true, onlyEfatura: true),
  ),
  ExploreCollection(
    code: 'REMOTE',
    title: 'Uzaktan hizmet',
    subtitle: 'Yazılım, tasarım, ders: şehir fark etmez',
    icon: Icons.laptop_rounded,
    hue: 220,
    apply: (MarketplaceSearch b) =>
        b.copyWith(workMode: 'REMOTE').withArea(const Area.all()),
  ),
  ExploreCollection(
    code: 'WARRANTY',
    title: 'Garantili işler',
    subtitle: 'En az 6 ay garanti veren uzmanlar',
    icon: Icons.verified_user_rounded,
    hue: 120,
    apply: (MarketplaceSearch b) => b.copyWith(minWarrantyMonths: 6),
  ),
  ExploreCollection(
    code: 'EXPERIENCED',
    title: 'Deneyimli uzmanlar',
    subtitle: 'En az 50 iş, en az 10 değerlendirme',
    icon: Icons.workspace_premium_rounded,
    hue: 20,
    apply: (MarketplaceSearch b) => b.copyWith(
        minHires: 50, minRatingCount: 10, sort: MarketplaceSort.mostHired),
  ),
  ExploreCollection(
    code: 'NEW',
    title: 'Yeni katılanlar',
    subtitle: 'Son 30 günde katılan uzmanlar',
    icon: Icons.new_releases_rounded,
    hue: 300,
    apply: (MarketplaceSearch b) =>
        b.copyWith(joinedWithinDays: 30, sort: MarketplaceSort.newest),
  ),
];

class MarketplacePage {
  const MarketplacePage(this.items, {this.hasMore = false, this.nextOffset});
  final List<MarketplaceItem> items;
  final bool hasMore;
  final int? nextOffset;
}

/// Parses a `search_marketplace.php` envelope (or bare list) into a page.
MarketplacePage marketplacePageFromJson(Object? r) {
  final Object? list = r is Map ? r['results'] : r;
  final List<MarketplaceItem> parsed = list is List
      ? list
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) =>
              marketplaceItemFromJson(m.cast<String, Object?>()))
          .toList(growable: false)
      : const <MarketplaceItem>[];
  final bool hasMore = r is Map && r['hasMore'] == true;
  final int? nextOffset = r is Map && r['nextOffset'] != null
      ? int.tryParse('${r['nextOffset']}')
      : null;
  return MarketplacePage(parsed,
      hasMore: hasMore, nextOffset: hasMore ? nextOffset : null);
}

abstract interface class MarketplaceRepository {
  Future<List<MarketplaceItem>> search(MarketplaceSearch search);
  Future<MarketplacePage> searchPage(MarketplaceSearch search,
      {int limit = 20, int offset = 0});
}

class ApiMarketplaceRepository implements MarketplaceRepository {
  ApiMarketplaceRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch search) async {
    final Object? r =
        await _api.get(kSearchMarketplacePath, query: search.toQuery());
    return marketplacePageFromJson(r).items;
  }

  @override
  Future<MarketplacePage> searchPage(MarketplaceSearch search,
      {int limit = 20, int offset = 0}) async {
    final Object? r = await _api.get(kSearchMarketplacePath,
        query: search.toQuery(limit: limit, offset: offset));
    return marketplacePageFromJson(r);
  }
}

/// Maps one `search_marketplace.php` row to the domain model.
MarketplaceItem marketplaceItemFromJson(Map<String, Object?> j) {
  String s(String k, [String fallback = '']) => '${j[k] ?? fallback}';
  int i(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
  // Rating columns arrive camelCase from search_marketplace.php but snake_case
  // from raw `pro_social_profiles` rows; accept both.
  final Object? ratingAvg = j['ratingAvg'] ?? j['rating_avg'];
  final Object? ratingCount = j['ratingCount'] ?? j['rating_count'];
  final String handle = s('proHandle').replaceFirst('@', '');
  final String cluster = s('clusterCode');
  final String availability = s('availabilityMode', 'OPEN');
  final int responseMinutes = i('responseTimeMinutes');
  // The pro's profession (profile title) names the tile; older rows without
  // it fall back to the cluster label.
  final String profession = s('professionTitle').trim();
  final String workMode = s('workMode', 'ONSITE');
  final String rawName = s('proName').trim();
  return MarketplaceItem(
    id: s('id'),
    title: s('skillTitle'),
    proName: rawName.isNotEmpty ? rawName : (handle.isEmpty ? 'Uzman' : handle),
    handle: handle,
    category: profession.isNotEmpty ? profession : _clusterLabel(cluster),
    city: s('city'),
    district: s('district'),
    // The server has no distance; response time stands in for "nearness".
    distanceKm: responseMinutes / 10,
    priceKurus: ((double.tryParse(s('priceTl')) ?? 0) * 100).round(),
    rating: double.tryParse('${ratingAvg ?? 0}') ?? 0,
    ratingCount: int.tryParse('${ratingCount ?? 0}') ?? 0,
    urgencyCode: 'P3_NORMAL',
    workMode: kMarketplaceWorkModes.any((m) => m.$1 == workMode)
        ? workMode
        : 'ONSITE',
    // `isOpenNow` (server, AUTO hours applied) wins; older rows fall back
    // to the mode alone.
    scheduleState: availability == 'ON_DUTY_24_7'
        ? 'DUTY_24_7'
        : j['isOpenNow'] is bool
            ? (j['isOpenNow'] == true ? 'OPEN_NOW' : 'CLOSED')
            : (availability == 'OPEN' ? 'OPEN_NOW' : 'CLOSED'),
    verifiedKyc: j['isKycVerified'] == true || s('isKycVerified') == '1',
    escrowEligible: true,
    corporateInvoice: j['hasEfatura'] == true,
    warrantyMonths: i('warrantyMonths'),
    coverUrl: s('posterUrl').isEmpty ? null : s('posterUrl'),
    likesCount: i('likesCount'),
    hiresCount: i('workRequestsCount'),
    // 0 or missing: no known owner, so a request cannot be addressed.
    proUserId: i('proUserId') > 0 ? i('proUserId') : null,
  );
}

String _clusterLabel(String code) {
  final String label = professionClusterLabel(code);
  return label.isNotEmpty ? label : (code.isEmpty ? 'Hizmet' : code);
}

/// Demo: filters and sorts the bundled listings offline through the domain
/// filter engine, plus the filters the engine lacks (district, service,
/// 24/7 duty, response time, e-invoice) and the newer sorts.
class DemoMarketplaceRepository implements MarketplaceRepository {
  const DemoMarketplaceRepository([this.items = demoMarketplace]);
  final List<MarketplaceItem> items;

  /// Demo items carry no response time; distance stands in for it (the API
  /// mapping divides minutes by 10, this multiplies back).
  static int responseMinutesOf(MarketplaceItem m) =>
      (m.distanceKm * 10).round();

  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch search) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final String service = trLower(search.service ?? '');
    final Iterable<MarketplaceItem> pool = items
        .where((MarketplaceItem m) =>
            search.cluster == null ||
            clusterOfProfession(m.category) == search.cluster)
        .where((MarketplaceItem m) =>
            (search.district ?? '').isEmpty || m.district == search.district)
        .where((MarketplaceItem m) =>
            service.isEmpty || trLower(m.title).contains(service))
        .where((MarketplaceItem m) =>
            !search.onlyDuty || m.scheduleState == 'DUTY_24_7')
        .where((MarketplaceItem m) =>
            search.maxResponseMinutes == null ||
            responseMinutesOf(m) <= search.maxResponseMinutes!)
        // ONSITE / REMOTE requests are also served by HYBRID pros (server rule).
        .where((MarketplaceItem m) =>
            search.workMode == null ||
            m.workMode == search.workMode ||
            ((search.workMode == 'ONSITE' || search.workMode == 'REMOTE') &&
                m.workMode == 'HYBRID'))
        .where((MarketplaceItem m) =>
            search.minRatingCount == null ||
            m.ratingCount >= search.minRatingCount!)
        .where((MarketplaceItem m) =>
            search.minHires == null || m.hiresCount >= search.minHires!)
        // Demo listings are all video clips; newer ids (m7+) stand in for
        // "joined recently" since the bundled data has no join date.
        .where((MarketplaceItem m) =>
            search.mediaType == null || search.mediaType == 'VIDEO')
        .where((MarketplaceItem m) =>
            search.joinedWithinDays == null || _demoOrdinal(m.id) >= 7)
        .where(
            (MarketplaceItem m) => !search.onlyEfatura || m.corporateInvoice);
    final List<MarketplaceItem> out = UstanomiDomain.filterMarketplaceListings(
        pool.toList(growable: false), search.toCriteria());
    switch (search.sort) {
      case MarketplaceSort.priceDesc:
        out.sort((MarketplaceItem a, MarketplaceItem b) =>
            b.priceKurus.compareTo(a.priceKurus));
      case MarketplaceSort.mostHired:
        out.sort((MarketplaceItem a, MarketplaceItem b) =>
            b.hiresCount.compareTo(a.hiresCount));
      case MarketplaceSort.mostLiked:
        out.sort((MarketplaceItem a, MarketplaceItem b) =>
            b.likesCount.compareTo(a.likesCount));
      case MarketplaceSort.newest:
        // Demo ids grow with age ("m1" is the oldest listing).
        out.sort((MarketplaceItem a, MarketplaceItem b) =>
            _demoOrdinal(b.id).compareTo(_demoOrdinal(a.id)));
      case MarketplaceSort.trending:
      case MarketplaceSort.rating:
      case MarketplaceSort.fastest:
      case MarketplaceSort.price:
        break;
    }
    return out;
  }

  @override
  Future<MarketplacePage> searchPage(MarketplaceSearch search,
      {int limit = 20, int offset = 0}) async {
    final List<MarketplaceItem> all = await this.search(search);
    final int safeLimit = limit.clamp(1, 50);
    final int safeOffset = offset.clamp(0, all.length);
    final List<MarketplaceItem> slice =
        all.skip(safeOffset).take(safeLimit).toList(growable: false);
    final bool hasMore = safeOffset + slice.length < all.length;
    return MarketplacePage(slice,
        hasMore: hasMore,
        nextOffset: hasMore ? safeOffset + slice.length : null);
  }

  static int _demoOrdinal(String id) =>
      int.tryParse(id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
}

final Provider<MarketplaceRepository> marketplaceRepositoryProvider =
    Provider<MarketplaceRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiMarketplaceRepository(api)
      : const DemoMarketplaceRepository();
});

const List<MarketplaceItem> demoMarketplace = <MarketplaceItem>[
  MarketplaceItem(
      id: 'k3-auto',
      coverUrl: 'https://picsum.photos/seed/ustanomi-oto/600/900',
      title: 'Seramik kaplama ve PPF kaplama',
      proName: 'Deniz Yılmaz',
      handle: 'deniz.kaplama',
      category: 'Oto Detailing & Kaplama',
      city: 'Konya',
      district: 'Karatay',
      distanceKm: 6.2,
      priceKurus: 350000,
      rating: 4.6,
      ratingCount: 26,
      urgencyCode: 'P3_NORMAL',
      workMode: 'WORKSHOP',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 0,
      likesCount: 80,
      hiresCount: 12),
  MarketplaceItem(
      id: 'm1',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m1/600/900',
      title: 'Sigorta panosu yenileme',
      proName: 'Mehmet Kaya',
      handle: 'mehmet.elektrik',
      category: 'Elektrik',
      city: 'İstanbul',
      district: 'Kadıköy',
      distanceKm: 2.4,
      priceKurus: 150000,
      rating: 4.9,
      ratingCount: 128,
      urgencyCode: 'P2_HIGH',
      workMode: 'ONSITE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: true,
      warrantyMonths: 12,
      likesCount: 1240,
      hiresCount: 310),
  MarketplaceItem(
      id: 'm2',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m2/600/900',
      title: 'Salon boyası ve alçı tamiri',
      proName: 'Ayşe Demir',
      handle: 'ayse.boya',
      category: 'Tadilat & Dekorasyon',
      city: 'Konya',
      district: 'Meram',
      distanceKm: 5.1,
      priceKurus: 420000,
      rating: 4.4, // below the "4,5+" chip on purpose
      ratingCount: 41,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 6,
      likesCount: 980,
      hiresCount: 122),
  MarketplaceItem(
      id: 'm3',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m3/600/900',
      title: 'Kırmadan su kaçağı tespiti',
      proName: 'Ali Çelik',
      handle: 'ali.tesisat',
      category: 'Tesisat',
      city: 'İzmir',
      district: 'Bornova',
      distanceKm: 3.7,
      priceKurus: 90000,
      rating: 4.7,
      ratingCount: 212,
      urgencyCode: 'P1_CRITICAL',
      workMode: 'ONSITE',
      scheduleState: 'DUTY_24_7',
      verifiedKyc: false,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 3,
      likesCount: 2310,
      hiresCount: 540),
  MarketplaceItem(
      id: 'm4',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m4/600/900',
      title: 'Özel ölçü mutfak ve gömme gardırop',
      proName: 'Zeynep Arslan',
      handle: 'zeynep.montaj',
      category: 'Özel Mobilya & İç Mimari',
      city: 'Konya',
      district: 'Selçuklu',
      distanceKm: 1.2,
      priceKurus: 60000,
      rating: 5.0,
      ratingCount: 9,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'CLOSED',
      verifiedKyc: true,
      escrowEligible: false,
      corporateInvoice: true,
      warrantyMonths: 12,
      likesCount: 3105,
      hiresCount: 802),
  // Not only home services: events and education.
  MarketplaceItem(
      id: 'm5',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m5/600/900',
      title: 'Düğün fotoğraf ve video çekimi',
      proName: 'Elif Yıldız',
      handle: 'elif.foto',
      category: 'Fotoğraf & Video',
      city: 'İstanbul',
      district: 'Beşiktaş',
      distanceKm: 4.2,
      priceKurus: 750000,
      rating: 4.8,
      ratingCount: 64,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: true,
      warrantyMonths: 0,
      likesCount: 1870,
      hiresCount: 95),
  MarketplaceItem(
      id: 'm6',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m6/600/900',
      title: 'LGS matematik özel ders',
      proName: 'Burak Aydın',
      handle: 'burak.ders',
      category: 'Özel Ders',
      city: 'Ankara',
      district: 'Keçiören',
      distanceKm: 6.0,
      priceKurus: 80000,
      rating: 4.6,
      ratingCount: 37,
      urgencyCode: 'P3_NORMAL',
      workMode: 'HYBRID', // lessons at home or online
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 0,
      likesCount: 640,
      hiresCount: 58),
  // Logistics, climate, digital and personal care so every cluster has a tile.
  MarketplaceItem(
      id: 'm7',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m7/600/900',
      title: 'Evden eve asansörlü nakliyat',
      proName: 'Hasan Koç',
      handle: 'hasan.nakliyat',
      category: 'Nakliyat',
      city: 'Kocaeli',
      district: 'Gebze',
      distanceKm: 0.8,
      priceKurus: 350000,
      rating: 4.5,
      ratingCount: 76,
      urgencyCode: 'P2_HIGH',
      workMode: 'ONSITE',
      scheduleState: 'DUTY_24_7',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: true,
      warrantyMonths: 0,
      likesCount: 410,
      hiresCount: 203),
  MarketplaceItem(
      id: 'm8',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m8/600/900',
      title: 'Klima montajı ve gaz dolumu',
      proName: 'Kerem Şahin',
      handle: 'kerem.klima',
      category: 'Klima & İklimlendirme',
      city: 'Konya',
      district: 'Karatay',
      distanceKm: 1.5,
      priceKurus: 45000,
      rating: 4.3,
      ratingCount: 18,
      urgencyCode: 'P2_HIGH',
      workMode: 'ONSITE',
      scheduleState: 'DUTY_24_7',
      verifiedKyc: false,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 6,
      likesCount: 220,
      hiresCount: 31),
  MarketplaceItem(
      id: 'm9',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m9/600/900',
      title: 'Kurumsal web sitesi ve e-ticaret',
      proName: 'Deniz Acar',
      handle: 'deniz.web',
      category: 'Yazılım & Web',
      city: 'Ankara',
      district: 'Çankaya',
      distanceKm: 0.5,
      priceKurus: 1500000,
      rating: 4.9,
      ratingCount: 52,
      urgencyCode: 'P3_NORMAL',
      workMode: 'REMOTE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: true,
      warrantyMonths: 0,
      likesCount: 1320,
      hiresCount: 88),
  MarketplaceItem(
      id: 'm10',
      coverUrl: 'https://picsum.photos/seed/ustanomi-m10/600/900',
      title: 'Evde saç kesimi ve bakım',
      proName: 'Selin Kurt',
      handle: 'selin.kuafor',
      category: 'Kuaför & Berber',
      city: 'İzmir',
      district: 'Konak',
      distanceKm: 2.0,
      priceKurus: 35000,
      rating: 4.8,
      ratingCount: 143,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 0,
      likesCount: 2890,
      hiresCount: 460),
];
