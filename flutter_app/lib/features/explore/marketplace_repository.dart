import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../../core/ustanomi_domain.dart';

const String kSearchMarketplacePath = String.fromEnvironment(
    'USTANOMI_SEARCH_PATH',
    defaultValue: '/api/search_marketplace.php');

/// Sort orders `search_marketplace.php` understands (`includes/marketplace.php`).
enum MarketplaceSort {
  trending('TRENDING', 'Trend'),
  price('PRICE_ASC', 'Fiyat'),
  fastest('FASTEST_ETA', 'En hızlı'),
  rating('RATING_DESC', 'En yüksek puan');

  const MarketplaceSort(this.code, this.label);
  final String code;
  final String label;
}

/// "En az puan" chips in the filter sheet: (threshold, label).
const List<(double, String)> kMarketplaceMinRatings = <(double, String)>[
  (4.0, '4+'),
  (4.5, '4,5+'),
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
    this.city,
    this.onlyOpen = false,
    this.onlyKyc = false,
    this.onlyEfatura = false,
    this.maxPriceKurus,
    this.minRating,
    this.sort = MarketplaceSort.trending,
  });

  final String query;
  final String? cluster;
  final String? city;
  final bool onlyOpen;
  final bool onlyKyc;

  /// Only pros who issue e-invoices (`users.efatura_badge`).
  final bool onlyEfatura;
  final int? maxPriceKurus;

  /// Lowest `rating_avg` (0..5) a pro must have; `null` = no rating filter.
  final double? minRating;
  final MarketplaceSort sort;

  bool get hasFilters =>
      cluster != null ||
      (city ?? '').isNotEmpty ||
      onlyOpen ||
      onlyKyc ||
      onlyEfatura ||
      maxPriceKurus != null ||
      minRating != null;

  MarketplaceSearch copyWith({
    String? query,
    Object? cluster = _unset,
    Object? city = _unset,
    bool? onlyOpen,
    bool? onlyKyc,
    bool? onlyEfatura,
    Object? maxPriceKurus = _unset,
    Object? minRating = _unset,
    MarketplaceSort? sort,
  }) =>
      MarketplaceSearch(
        query: query ?? this.query,
        cluster: cluster == _unset ? this.cluster : cluster as String?,
        city: city == _unset ? this.city : city as String?,
        onlyOpen: onlyOpen ?? this.onlyOpen,
        onlyKyc: onlyKyc ?? this.onlyKyc,
        onlyEfatura: onlyEfatura ?? this.onlyEfatura,
        maxPriceKurus: maxPriceKurus == _unset
            ? this.maxPriceKurus
            : maxPriceKurus as int?,
        minRating: minRating == _unset ? this.minRating : minRating as double?,
        sort: sort ?? this.sort,
      );

  /// GET parameters for `search_marketplace.php` (only what is set).
  Map<String, Object?> toQuery() => <String, Object?>{
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (cluster != null) 'cluster': cluster,
        if ((city ?? '').isNotEmpty) 'city': city,
        if (onlyOpen) 'onlyOpen': '1',
        if (onlyKyc) 'onlyKyc': '1',
        if (onlyEfatura) 'onlyEfatura': '1',
        if (maxPriceKurus != null) 'maxPriceTl': maxPriceKurus! ~/ 100,
        if (minRating != null) 'minRating': minRating,
        'sortBy': sort.code,
        'currency': 'TRY',
      };

  /// Same search expressed for the offline domain filter (demo mode).
  MarketplaceFilterCriteria toCriteria() => MarketplaceFilterCriteria(
        query: query,
        city: city,
        onlyOpenNow: onlyOpen,
        onlyVerifiedKyc: onlyKyc,
        maxPriceKurus: maxPriceKurus,
        minRating: minRating,
        sortBy: switch (sort) {
          MarketplaceSort.price => 'PRICE_ASC',
          // Demo items have no response time; distance stands in for "fastest".
          MarketplaceSort.fastest => 'DISTANCE_ASC',
          MarketplaceSort.rating => 'RATING_DESC',
          MarketplaceSort.trending => 'TRENDING',
        },
      );

  @override
  bool operator ==(Object other) =>
      other is MarketplaceSearch &&
      other.query == query &&
      other.cluster == cluster &&
      other.city == city &&
      other.onlyOpen == onlyOpen &&
      other.onlyKyc == onlyKyc &&
      other.onlyEfatura == onlyEfatura &&
      other.maxPriceKurus == maxPriceKurus &&
      other.minRating == minRating &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(query, cluster, city, onlyOpen, onlyKyc,
      onlyEfatura, maxPriceKurus, minRating, sort);
}

const Object _unset = Object();

abstract interface class MarketplaceRepository {
  Future<List<MarketplaceItem>> search(MarketplaceSearch search);
}

class ApiMarketplaceRepository implements MarketplaceRepository {
  ApiMarketplaceRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch search) async {
    final Object? r =
        await _api.get(kSearchMarketplacePath, query: search.toQuery());
    final Object? list = r is Map ? r['results'] : r;
    if (list is! List) return const <MarketplaceItem>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            marketplaceItemFromJson(m.cast<String, Object?>()))
        .toList(growable: false);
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
  return MarketplaceItem(
    id: s('id'),
    title: s('skillTitle'),
    proName: handle.isEmpty ? 'Uzman' : handle,
    handle: handle,
    category: _clusterLabel(cluster),
    city: s('city'),
    district: s('district'),
    // The server has no distance; response time stands in for "nearness".
    distanceKm: responseMinutes / 10,
    priceKurus: ((double.tryParse(s('priceTl')) ?? 0) * 100).round(),
    rating: double.tryParse('${ratingAvg ?? 0}') ?? 0,
    ratingCount: int.tryParse('${ratingCount ?? 0}') ?? 0,
    urgencyCode: 'P3_NORMAL',
    workMode: 'ONSITE',
    scheduleState: switch (availability) {
      'ON_DUTY_24_7' => 'DUTY_24_7',
      'OPEN' => 'OPEN_NOW',
      _ => 'CLOSED',
    },
    verifiedKyc: j['isKycVerified'] == true || s('isKycVerified') == '1',
    escrowEligible: true,
    corporateInvoice: j['hasEfatura'] == true,
    warrantyMonths: 0,
    likesCount: i('likesCount'),
    hiresCount: i('workRequestsCount'),
  );
}

String _clusterLabel(String code) {
  final String label = professionClusterLabel(code);
  return label.isNotEmpty ? label : (code.isEmpty ? 'Hizmet' : code);
}

/// Demo: filters and sorts the bundled listings offline (cluster chip,
/// `minRating`, every [MarketplaceSort]) through the domain filter engine.
class DemoMarketplaceRepository implements MarketplaceRepository {
  const DemoMarketplaceRepository([this.items = demoMarketplace]);
  final List<MarketplaceItem> items;

  @override
  Future<List<MarketplaceItem>> search(MarketplaceSearch search) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final Iterable<MarketplaceItem> pool = items
        .where((MarketplaceItem m) =>
            search.cluster == null ||
            clusterOfProfession(m.category) == search.cluster)
        .where(
            (MarketplaceItem m) => !search.onlyEfatura || m.corporateInvoice);
    return UstanomiDomain.filterMarketplaceListings(
        pool.toList(growable: false), search.toCriteria());
  }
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
      id: 'm1',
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
      title: 'Salon boya badana',
      proName: 'Ayşe Demir',
      handle: 'ayse.boya',
      category: 'Boya & Badana',
      city: 'Ankara',
      district: 'Çankaya',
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
      title: 'Gardırop ve mutfak montajı',
      proName: 'Zeynep Arslan',
      handle: 'zeynep.montaj',
      category: 'Mobilya Montaj',
      city: 'Bursa',
      district: 'Nilüfer',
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
      title: 'LGS matematik özel ders',
      proName: 'Burak Aydın',
      handle: 'burak.ders',
      category: 'Özel Ders',
      city: 'Ankara',
      district: 'Kızılay',
      distanceKm: 6.0,
      priceKurus: 80000,
      rating: 4.6,
      ratingCount: 37,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'OPEN_NOW',
      verifiedKyc: true,
      escrowEligible: true,
      corporateInvoice: false,
      warrantyMonths: 0,
      likesCount: 640,
      hiresCount: 58),
];
