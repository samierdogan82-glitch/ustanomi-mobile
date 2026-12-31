import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/areas.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_repository.dart' show AuthUser;
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../reviews/review_models.dart' show formatRating;
import 'area_picker.dart';
import 'marketplace_repository.dart';

export 'marketplace_repository.dart' show demoMarketplace;

/// Debounce applied to typed queries before they hit the server.
const Duration kExploreDebounce = Duration(milliseconds: 350);

/// The three faces of Explore: the pros that match (first, and where Explore
/// opens), the taxonomy browser, or a ready-made collection.
enum ExploreTab {
  pros('Uzmanlar', Icons.people_alt_rounded),
  categories('Kategoriler', Icons.grid_view_rounded),
  quick('Hızlı erişim', Icons.bolt_rounded);

  const ExploreTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

final NotifierProvider<ExploreTabController, ExploreTab> exploreTabProvider =
    NotifierProvider<ExploreTabController, ExploreTab>(
        ExploreTabController.new);

class ExploreTabController extends Notifier<ExploreTab> {
  @override
  ExploreTab build() => ExploreTab.pros;
  void select(ExploreTab tab) => state = tab;
}

/// One remembered search ("Son aramalar" on the Kategoriler tab): what the
/// chip says and the search it re-applies. Kept for the session only.
class RecentSearch {
  const RecentSearch(this.label, this.search);
  final String label;
  final MarketplaceSearch search;
}

/// Newest first, at most [kRecentSearchesMax], one per label.
const int kRecentSearchesMax = 8;

final NotifierProvider<RecentSearches, List<RecentSearch>>
    recentSearchesProvider =
    NotifierProvider<RecentSearches, List<RecentSearch>>(RecentSearches.new);

class RecentSearches extends Notifier<List<RecentSearch>> {
  @override
  List<RecentSearch> build() => const <RecentSearch>[];

  void remember(String label, MarketplaceSearch search) {
    final String l = label.trim();
    if (l.isEmpty) return;
    state = <RecentSearch>[
      RecentSearch(l, search),
      ...state.where((RecentSearch r) => r.label != l),
    ].take(kRecentSearchesMax).toList(growable: false);
  }

  void clear() => state = const <RecentSearch>[];
}

/// The current marketplace search (query + taxonomy + area + filters + sort).
final NotifierProvider<ExploreSearch, MarketplaceSearch> exploreSearchProvider =
    NotifierProvider<ExploreSearch, MarketplaceSearch>(ExploreSearch.new);

class ExploreSearch extends Notifier<MarketplaceSearch> {
  Timer? _debounce;

  @override
  MarketplaceSearch build() {
    ref.onDispose(() => _debounce?.cancel());
    return const MarketplaceSearch();
  }

  /// Typed text: waits for the user to pause before searching.
  void setQuery(String q) {
    _debounce?.cancel();
    _debounce = Timer(kExploreDebounce, () {
      state = state.copyWith(query: q);
      if (q.trim().length >= 2) _remember(q.trim());
    });
  }

  void _remember(String label) =>
      ref.read(recentSearchesProvider.notifier).remember(label, state);

  void update(MarketplaceSearch Function(MarketplaceSearch s) change) =>
      state = change(state);

  void setCluster(String? cluster) => state = state.withCluster(cluster);
  void setProfession(String? profession) {
    state = state.withProfession(profession);
    if (profession != null) _remember(profession);
  }

  void setService(String? service) {
    state = state.withService(service);
    if (service != null) _remember(service);
  }

  void setArea(Area area) => state = state.withArea(area);
  void toggleOpen() => state = state.copyWith(onlyOpen: !state.onlyOpen);
  void toggleDuty() => state = state.copyWith(onlyDuty: !state.onlyDuty);
  void toggleKyc() => state = state.copyWith(onlyKyc: !state.onlyKyc);
  void setSort(MarketplaceSort sort) => state = state.copyWith(sort: sort);
  void setCity(String? city) => state =
      state.withArea(Area(city: (city ?? '').trim().isEmpty ? null : city));
  void setPriceRange({int? minKurus, int? maxKurus}) =>
      state = state.copyWith(minPriceKurus: minKurus, maxPriceKurus: maxKurus);
  void setMaxPriceKurus(int? kurus) =>
      state = state.copyWith(maxPriceKurus: kurus);
  void setMinRating(double? rating) =>
      state = state.copyWith(minRating: rating);
  void setMaxResponseMinutes(int? minutes) =>
      state = state.copyWith(maxResponseMinutes: minutes);

  /// The switches of the filter sheet at once.
  void setFlags(
          {required bool onlyOpen,
          required bool onlyKyc,
          required bool onlyEfatura,
          bool? onlyDuty}) =>
      state = state.copyWith(
          onlyOpen: onlyOpen,
          onlyKyc: onlyKyc,
          onlyEfatura: onlyEfatura,
          onlyDuty: onlyDuty);

  /// A "Hızlı erişim" collection on top of the current query and area.
  void applyCollection(ExploreCollection c) {
    state = c.apply(MarketplaceSearch(
        query: state.query, city: state.city, district: state.district));
    _remember(c.title);
  }

  /// Re-applies a remembered search as it was.
  void restore(RecentSearch r) => state = r.search;

  /// Everything except the typed text and the area; the sort returns to Trend.
  void clearFilters() => state = MarketplaceSearch(
      query: state.query, city: state.city, district: state.district);
}

final FutureProvider<List<MarketplaceItem>> exploreResultsProvider =
    FutureProvider<List<MarketplaceItem>>((Ref ref) {
  final MarketplaceSearch search = ref.watch(exploreSearchProvider);
  return ref.watch(marketplaceRepositoryProvider).search(search);
});

class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<MarketplaceItem>> results =
        ref.watch(exploreResultsProvider);
    final MarketplaceSearch search = ref.watch(exploreSearchProvider);
    final ExploreSearch ctl = ref.read(exploreSearchProvider.notifier);
    final ExploreTab tab = ref.watch(exploreTabProvider);
    final ExploreTabController tabs = ref.read(exploreTabProvider.notifier);
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool showSyntheticSample =
        localSample && !search.hasFilters && search.query.trim().isEmpty;

    Future<void> pickArea() async {
      final Area? a = await showAreaPicker(context, initial: search.area);
      if (a != null) {
        ctl.setArea(a);
      }
    }

    void showPros() => tabs.select(ExploreTab.pros);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(exploreResultsProvider);
          await ref.read(exploreResultsProvider.future);
        },
        child: CustomScrollView(slivers: <Widget>[
          SliverToBoxAdapter(
            child: _ExploreHeader(
              areaLabel: localSample && search.area.isAll
                  ? 'Konya'
                  : search.area.label,
              isAll: search.area.isAll,
              onPickArea: pickArea,
              onClearArea: () => ctl.setArea(const Area.all()),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            sliver: SliverToBoxAdapter(
              child: SearchBar(
                hintText: 'Usta veya hizmet ara',
                leading:
                    Icon(Icons.search_rounded, color: context.colors.textMuted),
                trailing: <Widget>[
                  if (results.isLoading)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  IconButton(
                    key: const Key('explore-search-filter'),
                    icon: Icon(Icons.filter_alt_outlined,
                        color: context.colors.textMuted),
                    tooltip: 'Filtrele',
                    onPressed: () => _openFilterSheet(context, search, ctl),
                  ),
                ],
                shape: WidgetStatePropertyAll<OutlinedBorder>(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                elevation: const WidgetStatePropertyAll<double>(0),
                backgroundColor:
                    WidgetStatePropertyAll<Color>(context.colors.bgElevated),
                onChanged: (String q) {
                  ctl.setQuery(q);
                  if (q.trim().isNotEmpty) showPros();
                },
              ),
            ),
          ),
          SliverToBoxAdapter(child: _TabBar(tab: tab, onSelect: tabs.select)),
          ...switch (tab) {
            ExploreTab.categories => <Widget>[
                _CategoriesTab(
                  onCluster: (String code) {
                    ctl.setCluster(code);
                    showPros();
                  },
                  onProfession: (String p) {
                    ctl.setProfession(p);
                    showPros();
                  },
                  onAllProfessions: () async {
                    final String? picked = await _openProfessionPickerSheet(
                        context, search.profession);
                    if (picked != null) {
                      ctl.setProfession(picked.isEmpty ? null : picked);
                      showPros();
                    }
                  },
                ),
              ],
            ExploreTab.quick => <Widget>[
                _QuickTab(
                  onToday: () {
                    ctl.update(
                        (MarketplaceSearch s) => s.copyWith(onlyOpen: true));
                    showPros();
                  },
                  onNearMe: () async {
                    await pickArea();
                    showPros();
                  },
                  onTopRated: () {
                    ctl.update((MarketplaceSearch s) => s.copyWith(
                        minRating: 4.5, sort: MarketplaceSort.rating));
                    showPros();
                  },
                  onVerified: () {
                    ctl.update(
                        (MarketplaceSearch s) => s.copyWith(onlyKyc: true));
                    showPros();
                  },
                  onSeeAll: () {
                    ctl.clearFilters();
                    showPros();
                  },
                ),
              ],
            ExploreTab.pros => <Widget>[
                SliverToBoxAdapter(child: _FilterRow(search: search, ctl: ctl)),
                if (search.cluster != null)
                  SliverToBoxAdapter(
                      child: _ProfessionRow(search: search, ctl: ctl)),
                if (search.profession != null &&
                    servicesOf(search.profession).isNotEmpty)
                  SliverToBoxAdapter(
                      child: _ServiceRow(search: search, ctl: ctl)),
                if (search.hasFilters)
                  SliverToBoxAdapter(
                      child: _ActiveFilters(search: search, ctl: ctl)),
                if (showSyntheticSample)
                  const _ResultsGrid(items: kSyntheticExploreItems)
                else
                  ...switch (results) {
                    AsyncValue<List<MarketplaceItem>>(
                      hasValue: true,
                      :final value
                    )
                        when value != null =>
                      <Widget>[
                        SliverToBoxAdapter(
                            child: _ResultHeader(
                                count: value.length, area: search.area)),
                        if (value.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: _EmptyResults(
                              search: search,
                              onClearFilters: ctl.clearFilters,
                              onAllTurkey: () => ctl.setArea(const Area.all()),
                            ),
                          )
                        else
                          _ResultsGrid(items: value),
                      ],
                    AsyncValue<List<MarketplaceItem>>(
                      hasError: true,
                      :final error
                    ) =>
                      <Widget>[
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _Message(
                            text: 'Arama yapılamadı: ${userMessage(error)}',
                            action: TextButton(
                              onPressed: () =>
                                  ref.invalidate(exploreResultsProvider),
                              child: const Text('Tekrar dene'),
                            ),
                          ),
                        ),
                      ],
                    _ => <Widget>[const _SkeletonList()],
                  },
              ],
          },
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Header: title + area + underline tabs (UST-150 023-025)
// ---------------------------------------------------------------------------

class _ExploreHeader extends StatelessWidget {
  const _ExploreHeader({
    required this.areaLabel,
    required this.isAll,
    required this.onPickArea,
    required this.onClearArea,
  });

  final String areaLabel;
  final bool isAll;
  final VoidCallback onPickArea;
  final VoidCallback onClearArea;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Keşfet',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: context.colors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
          if (!isAll)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton(
                key: const Key('explore-area-clear'),
                onPressed: onClearArea,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child:
                    const Text(kAllTurkeyLabel, style: TextStyle(fontSize: 12)),
              ),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 165, minHeight: 44),
            child: Semantics(
              button: true,
              label: 'Bölge: $areaLabel',
              child: InkWell(
                key: const Key('explore-area'),
                onTap: onPickArea,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.place_outlined,
                          size: 17, color: context.colors.amberText),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          areaLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.onSelect});
  final ExploreTab tab;
  final ValueChanged<ExploreTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.colors.borderSubtle, width: 1),
        ),
      ),
      child: Row(
        children: <Widget>[
          for (final ExploreTab t in ExploreTab.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: t == tab,
                label: t.label,
                excludeSemantics: true,
                child: GestureDetector(
                  key: Key('explore-tab-${t.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: t == tab
                              ? context.colors.accentAmber
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      t.label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight:
                            t == tab ? FontWeight.w700 : FontWeight.w600,
                        color: t == tab
                            ? context.colors.textPrimary
                            : context.colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Kategoriler (UST-150 024)
// ---------------------------------------------------------------------------

class _CategoryEntry {
  const _CategoryEntry({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.clusterCode,
    this.profession,
  });
  final String keyName;
  final IconData icon;
  final String title;
  final String subtitle;
  final String? clusterCode;
  final String? profession;
}

const List<_CategoryEntry> _kCategoriesList = <_CategoryEntry>[
  _CategoryEntry(
    keyName: 'cluster-card-HOME_TECH',
    icon: Icons.build_outlined,
    title: 'Tamir ve montaj',
    subtitle: 'Marangoz, tesisatçı, teknisyen',
    clusterCode: 'HOME_TECH',
  ),
  _CategoryEntry(
    keyName: 'cluster-card-EVENTS_MEDIA',
    icon: Icons.crop_original_outlined,
    title: 'Etkinlik ve sanat',
    subtitle: 'Müzisyen, fotoğrafçı',
    clusterCode: 'EVENTS_MEDIA',
  ),
  _CategoryEntry(
    keyName: 'cluster-card-EDUCATION_CONSULT',
    icon: Icons.article_outlined,
    title: 'Eğitim',
    subtitle: 'Özel ders, dil, müzik',
    clusterCode: 'EDUCATION_CONSULT',
  ),
  _CategoryEntry(
    keyName: 'cluster-card-FOOD',
    icon: Icons.shopping_bag_outlined,
    title: 'Yeme içme',
    subtitle: 'Pastacı, yerel üretici',
    profession: 'İkram & Catering',
  ),
];

class _CategoriesTab extends StatelessWidget {
  const _CategoriesTab({
    required this.onCluster,
    required this.onProfession,
    required this.onAllProfessions,
  });
  final ValueChanged<String> onCluster;
  final ValueChanged<String> onProfession;
  final VoidCallback onAllProfessions;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      sliver: SliverList.list(children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            'İhtiyacına göre ara',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: context.colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: context.colors.bgSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.borderSubtle),
          ),
          child: Column(
            children: <Widget>[
              for (int i = 0; i < _kCategoriesList.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: context.colors.borderSubtle,
                  ),
                Semantics(
                  button: true,
                  label:
                      '${_kCategoriesList[i].title}, ${_kCategoriesList[i].subtitle}',
                  child: InkWell(
                    key: Key(_kCategoriesList[i].keyName),
                    borderRadius: BorderRadius.vertical(
                      top: i == 0 ? const Radius.circular(18) : Radius.zero,
                      bottom: i == _kCategoriesList.length - 1
                          ? const Radius.circular(18)
                          : Radius.zero,
                    ),
                    onTap: () {
                      final _CategoryEntry entry = _kCategoriesList[i];
                      if (entry.clusterCode != null) {
                        onCluster(entry.clusterCode!);
                      } else if (entry.profession != null) {
                        onProfession(entry.profession!);
                      }
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 15),
                        child: Row(
                          children: <Widget>[
                            Icon(_kCategoriesList[i].icon,
                                size: 20, color: context.colors.textMuted),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    _kCategoriesList[i].title,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: context.colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _kCategoriesList[i].subtitle,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: context.colors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded,
                                color: context.colors.textMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          key: const Key('categories-all-professions'),
          onPressed: onAllProfessions,
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.accentAmber,
            foregroundColor: context.colors.onAccent,
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
            textStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          child: const Text('Tüm meslekler'),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Hızlı erişim (UST-150 025)
// ---------------------------------------------------------------------------

class _QuickTab extends StatelessWidget {
  const _QuickTab({
    required this.onToday,
    required this.onNearMe,
    required this.onTopRated,
    required this.onVerified,
    required this.onSeeAll,
  });
  final VoidCallback onToday;
  final VoidCallback onNearMe;
  final VoidCallback onTopRated;
  final VoidCallback onVerified;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final List<
        ({
          String keyName,
          IconData icon,
          Color? iconColor,
          String title,
          VoidCallback onTap
        })> items = <({
      String keyName,
      IconData icon,
      Color? iconColor,
      String title,
      VoidCallback onTap
    })>[
      (
        keyName: 'collection-TODAY',
        icon: Icons.access_time_rounded,
        iconColor: null,
        title: 'Bugün müsait',
        onTap: onToday,
      ),
      (
        keyName: 'collection-NEAR',
        icon: Icons.place_outlined,
        iconColor: null,
        title: 'Yakınımdaki ustalar',
        onTap: onNearMe,
      ),
      (
        keyName: 'collection-TOP',
        icon: Icons.star_rounded,
        iconColor: null,
        title: 'Yüksek puanlı',
        onTap: onTopRated,
      ),
      (
        keyName: 'collection-VERIFIED',
        icon: Icons.check_circle_rounded,
        iconColor: const Color(0xFF1F6B4E),
        title: 'Doğrulanmış uzmanlar',
        onTap: onVerified,
      ),
    ];

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      sliver: SliverList.list(children: <Widget>[
        Text(
          'Hazır aramalar',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: context.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: context.colors.bgSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.borderSubtle),
          ),
          child: Column(
            children: <Widget>[
              for (int i = 0; i < items.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: context.colors.borderSubtle,
                  ),
                InkWell(
                  key: Key(items[i].keyName),
                  borderRadius: BorderRadius.vertical(
                    top: i == 0 ? const Radius.circular(18) : Radius.zero,
                    bottom: i == items.length - 1
                        ? const Radius.circular(18)
                        : Radius.zero,
                  ),
                  onTap: items[i].onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 16),
                    child: Row(
                      children: <Widget>[
                        Icon(items[i].icon,
                            size: 20,
                            color:
                                items[i].iconColor ?? context.colors.textMuted),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            items[i].title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: context.colors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            color: context.colors.textMuted),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          key: const Key('quick-see-all'),
          onPressed: onSeeAll,
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.accentAmber,
            foregroundColor: context.colors.onAccent,
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
            textStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          child: const Text('Tüm sonuçları gör'),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Uzmanlar: filter rows, active filters, results
// ---------------------------------------------------------------------------

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.search, required this.ctl});
  final MarketplaceSearch search;
  final ExploreSearch ctl;

  @override
  Widget build(BuildContext context) {
    final int n = search.activeFilterCount;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: <Widget>[
            _DarkFilterChip(
              key: const Key('explore-filter'),
              label: n > 0 ? 'Filtrele ($n)' : 'Filtrele',
              icon: Icons.tune_rounded,
              onTap: () => _openFilterSheet(context, search, ctl),
            ),
            _Chip(
              key: const Key('explore-sort'),
              label: search.sort == MarketplaceSort.trending
                  ? 'Sırala'
                  : search.sort.label,
              selected: search.sort != MarketplaceSort.trending,
              onTap: () => _openSortSheet(context, search, ctl),
            ),
            _Chip(
              key: const Key('explore-stories-chip'),
              label: 'Hikâyeler',
              selected: false,
              onTap: () => context.push('/explore/stories'),
            ),
            _Chip(
              key: const Key('explore-nearby-chip'),
              label: 'Bölgeler',
              selected: false,
              onTap: () => context.push('/explore/nearby'),
            ),
            const SizedBox(width: 8),
            for (final (String?, String) c in kMarketplaceClusters)
              _Chip(
                label: c.$2,
                icon: c.$1 == null ? null : clusterByCode(c.$1!)?.icon,
                selected: c.$1 != null && search.cluster == c.$1,
                onTap: () => ctl.setCluster(c.$1),
              ),
            _Chip(
                label: 'Şu an açık',
                selected: search.onlyOpen,
                onTap: ctl.toggleOpen),
            _Chip(
                label: '7/24',
                icon: Icons.emergency_rounded,
                selected: search.onlyDuty,
                onTap: ctl.toggleDuty),
            _Chip(
                label: 'Onaylı uzman',
                icon: Icons.verified_rounded,
                selected: search.onlyKyc,
                onTap: ctl.toggleKyc),
          ],
        ),
      ),
    );
  }
}

class _DarkFilterChip extends StatelessWidget {
  const _DarkFilterChip({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: context.colors.textPrimary,
        shape: const StadiumBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 15, color: context.colors.bgPrimary),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.colors.bgPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Second row: the professions of the chosen cluster ("Tümü" = whole cluster).
class _ProfessionRow extends StatelessWidget {
  const _ProfessionRow({required this.search, required this.ctl});
  final MarketplaceSearch search;
  final ExploreSearch ctl;

  @override
  Widget build(BuildContext context) {
    final List<String> professions = professionsOfCluster(search.cluster);
    return SizedBox(
      height: 40,
      child: ListView(
        key: const Key('explore-professions'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        children: <Widget>[
          _Chip(
              label: 'Tümü',
              selected: search.profession == null,
              dense: true,
              onTap: () => ctl.setProfession(null)),
          for (final String p in professions)
            _Chip(
                key: Key('profession-chip-$p'),
                label: p,
                selected: search.profession == p,
                dense: true,
                onTap: () =>
                    ctl.setProfession(search.profession == p ? null : p)),
        ],
      ),
    );
  }
}

/// Third row: services of the chosen profession.
class _ServiceRow extends StatelessWidget {
  const _ServiceRow({required this.search, required this.ctl});
  final MarketplaceSearch search;
  final ExploreSearch ctl;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        key: const Key('explore-services'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        children: <Widget>[
          for (final String s in servicesOf(search.profession))
            _Chip(
                key: Key('service-chip-$s'),
                label: s,
                icon: Icons.label_outline_rounded,
                selected: search.service == s,
                dense: true,
                onTap: () => ctl.setService(search.service == s ? null : s)),
        ],
      ),
    );
  }
}

/// Removable summary of what is applied, so nothing filters silently.
class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.search, required this.ctl});
  final MarketplaceSearch search;
  final ExploreSearch ctl;

  @override
  Widget build(BuildContext context) {
    final List<(String, VoidCallback)> chips = <(String, VoidCallback)>[
      if (!search.area.isAll)
        (search.area.label, () => ctl.setArea(const Area.all())),
      if (search.service != null)
        (search.service!, () => ctl.setService(null))
      else if (search.profession != null)
        (search.profession!, () => ctl.setProfession(null))
      else if (search.cluster != null)
        (professionClusterLabel(search.cluster!), () => ctl.setCluster(null)),
      if (search.minPriceKurus != null || search.maxPriceKurus != null)
        (
          _priceLabel(search.minPriceKurus, search.maxPriceKurus),
          () => ctl.setPriceRange()
        ),
      if (search.minRating != null)
        (
          '${formatRating(search.minRating!)}+ puan',
          () => ctl.setMinRating(null)
        ),
      if (search.maxResponseMinutes != null)
        (
          _responseLabel(search.maxResponseMinutes!),
          () => ctl.setMaxResponseMinutes(null)
        ),
      if (search.workMode != null)
        (
          workModeLabel(search.workMode!),
          () => ctl.update((MarketplaceSearch s) => s.copyWith(workMode: null))
        ),
      if (search.minWarrantyMonths != null)
        (
          'Garanti ${_monthsLabel(search.minWarrantyMonths!)}',
          () => ctl.update(
              (MarketplaceSearch s) => s.copyWith(minWarrantyMonths: null))
        ),
      if (search.minRatingCount != null)
        (
          '${search.minRatingCount}+ değerlendirme',
          () => ctl
              .update((MarketplaceSearch s) => s.copyWith(minRatingCount: null))
        ),
      if (search.minHires != null)
        (
          '${search.minHires}+ iş',
          () => ctl.update((MarketplaceSearch s) => s.copyWith(minHires: null))
        ),
      if (search.mediaType != null)
        (
          search.mediaType == 'PHOTO' ? 'Fotoğraflı ilan' : 'Videolu ilan',
          () => ctl.update((MarketplaceSearch s) => s.copyWith(mediaType: null))
        ),
      if (search.joinedWithinDays != null)
        (
          'Yeni: ${_joinedLabel(search.joinedWithinDays!)}',
          () => ctl.update(
              (MarketplaceSearch s) => s.copyWith(joinedWithinDays: null))
        ),
      if (search.onlyOpen) ('Şu an açık', ctl.toggleOpen),
      if (search.onlyDuty) ('7/24 nöbetçi', ctl.toggleDuty),
      if (search.onlyKyc) ('Onaylı', ctl.toggleKyc),
      if (search.onlyEfatura)
        (
          'e-Fatura',
          () => ctl
              .update((MarketplaceSearch s) => s.copyWith(onlyEfatura: false))
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(spacing: 6, runSpacing: 6, children: <Widget>[
        for (final (String, VoidCallback) c in chips)
          InputChip(
            label: Text(c.$1),
            onDeleted: c.$2,
            deleteIconColor: context.colors.textMuted,
            deleteButtonTooltipMessage: 'Kaldır',
            backgroundColor: context.colors.accentAmber.withValues(alpha: 0.12),
            side: BorderSide.none,
            labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.colors.amberText),
            visualDensity: VisualDensity.compact,
          ),
        if (chips.length > 1)
          ActionChip(
            key: const Key('explore-clear-all'),
            label: const Text('Temizle'),
            onPressed: ctl.clearFilters,
            backgroundColor: context.colors.bgElevated,
            side: BorderSide.none,
            labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary),
            visualDensity: VisualDensity.compact,
          ),
      ]),
    );
  }
}

String _monthsLabel(int months) =>
    months % 12 == 0 ? '${months ~/ 12} yıl+' : '$months ay+';

String _joinedLabel(int days) {
  for (final (int, String) w in kMarketplaceJoinedWindows) {
    if (w.$1 == days) return w.$2;
  }
  return 'son $days gün';
}

String _priceLabel(int? minKurus, int? maxKurus) {
  String tl(int k) => UstanomiDomain.formatMoneyFromKurus(k);
  if (minKurus != null && maxKurus != null) {
    return '${tl(minKurus)} – ${tl(maxKurus)}';
  }
  if (maxKurus != null) return '≤ ${tl(maxKurus)}';
  return '≥ ${tl(minKurus!)}';
}

String _responseLabel(int minutes) {
  for (final (int, String) r in kMarketplaceResponseTimes) {
    if (r.$1 == minutes) return r.$2;
  }
  return minutes < 60 ? '$minutes dk içinde' : '${minutes ~/ 60} saat içinde';
}

class _ResultHeader extends StatelessWidget {
  const _ResultHeader({required this.count, required this.area});
  final int count;
  final Area area;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text(
        count == 0
            ? '${area.label} için sonuç yok'
            : '$count uzman · ${area.label}',
        key: const Key('explore-result-header'),
        style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.colors.textMuted),
      ),
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults(
      {required this.search,
      required this.onClearFilters,
      required this.onAllTurkey});
  final MarketplaceSearch search;
  final VoidCallback onClearFilters;
  final VoidCallback onAllTurkey;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: context.colors.accentCoral.withAlpha(32),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.info_outline_rounded,
                size: 28, color: context.colors.accentCoral),
          ),
          const SizedBox(height: 12),
          Text('Sonuç bulunamadı',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary)),
          const SizedBox(height: 6),
          Text(
            !search.area.isAll
                ? 'Bu bölgede eşleşen uzman yok. Aramayı genişlet ya da talep aç; uzmanlar sana teklif versin.'
                : 'Filtreleri gevşet ya da talep aç; uzmanlar sana teklif versin.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.textMuted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              if (search.hasFilters)
                OutlinedButton.icon(
                  onPressed: onClearFilters,
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                  label: const Text('Filtreleri temizle'),
                ),
              if (!search.area.isAll)
                OutlinedButton.icon(
                  key: const Key('explore-empty-all-turkey'),
                  onPressed: onAllTurkey,
                  icon: const Icon(Icons.public_rounded, size: 18),
                  label: const Text("Tüm Türkiye'de ara"),
                ),
              FilledButton.icon(
                key: const Key('explore-empty-request'),
                onPressed: () => context.push('/requests/new'),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Talep oluştur'),
              ),
            ],
          ),
        ]),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
      {super.key,
      required this.label,
      required this.selected,
      this.icon,
      this.onTap,
      this.dense = false});
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        avatar: icon == null
            ? null
            : Icon(icon,
                size: 16,
                color: selected
                    ? context.colors.onAccent
                    : context.colors.textPrimary),
        selected: selected,
        showCheckmark: false,
        visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
        onSelected: onTap == null ? null : (_) => onTap!(),
        selectedColor: context.colors.accentAmber,
        backgroundColor: context.colors.bgSurface,
        side: selected
            ? BorderSide.none
            : BorderSide(color: context.colors.borderSubtle),
        shape: const StadiumBorder(),
        labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected
                ? context.colors.onAccent
                : context.colors.textPrimary),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Filter sheet
// ---------------------------------------------------------------------------

Future<void> _openFilterSheet(
    BuildContext context, MarketplaceSearch search, ExploreSearch ctl) {
  Area area = search.area;
  String? profession = search.profession;
  final TextEditingController minPrice = TextEditingController(
      text: search.minPriceKurus == null
          ? ''
          : '${search.minPriceKurus! ~/ 100}');
  final TextEditingController maxPrice = TextEditingController(
      text: search.maxPriceKurus == null
          ? ''
          : '${search.maxPriceKurus! ~/ 100}');
  double? minRating = search.minRating;
  int? maxResponse = search.maxResponseMinutes;
  MarketplaceSort sort = search.sort;
  bool onlyOpen = search.onlyOpen;
  bool onlyDuty = search.onlyDuty;
  bool onlyKyc = search.onlyKyc;
  bool onlyEfatura = search.onlyEfatura;
  String? workMode = search.workMode;
  int? minWarranty = search.minWarrantyMonths;
  int? minReviews = search.minRatingCount;
  int? minHires = search.minHires;
  String? mediaType = search.mediaType;
  int? joinedDays = search.joinedWithinDays;
  int? parseTl(String raw) {
    final int? tl = int.tryParse(raw.trim().replaceAll('.', ''));
    return tl == null || tl <= 0 ? null : tl * 100;
  }

  (int?, int?) currentBand() =>
      (parseTl(minPrice.text), parseTl(maxPrice.text));

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(UstanomiTokens.radiusLg))),
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext ctx, StateSetter setSheetState) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 16, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(children: <Widget>[
              const Expanded(
                child: Text('Filtrele',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Kapat',
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
            const SizedBox(height: 8),
            _SheetHeader(
                Icons.place_rounded, context.colors.amberText, 'Bölge'),
            const SizedBox(height: 6),
            Material(
              color: context.colors.bgElevated,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: ListTile(
                key: const Key('filter-city'),
                dense: true,
                leading:
                    Icon(Icons.place_rounded, color: context.colors.amberText),
                title: Text(area.label,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                    area.isAll
                        ? 'İl ve ilçe seçmek için dokun'
                        : (districtsOf(area.city).isNotEmpty &&
                                (area.district ?? '').isEmpty
                            ? 'Tüm ilçeler'
                            : 'Değiştirmek için dokun'),
                    style: const TextStyle(fontSize: 11)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final Area? a = await showAreaPicker(ctx, initial: area);
                  if (a != null) setSheetState(() => area = a);
                },
              ),
            ),
            const SizedBox(height: 12),
            _SheetHeader(
                Icons.build_outlined, context.colors.amberText, 'Meslek'),
            const SizedBox(height: 6),
            Material(
              color: context.colors.bgElevated,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: ListTile(
                key: const Key('filter-profession'),
                dense: true,
                leading:
                    Icon(Icons.build_outlined, color: context.colors.amberText),
                title: Text(profession ?? 'Tüm meslekler',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Uzmanlık alanı seçmek için dokun',
                    style: TextStyle(fontSize: 11)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final String? picked =
                      await _openProfessionPickerSheet(ctx, profession);
                  if (picked != null) {
                    setSheetState(
                        () => profession = picked.isEmpty ? null : picked);
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            _SheetHeader(Icons.payments_rounded, context.colors.accentSecondary,
                'Fiyat aralığı (başlangıç fiyatı)'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final (int?, int?, String) b in kMarketplacePriceBands)
                ChoiceChip(
                  key: Key('filter-price-${b.$3}'),
                  label: Text(b.$3),
                  selected: currentBand() == (b.$1, b.$2),
                  onSelected: (_) => setSheetState(() {
                    final bool active = currentBand() == (b.$1, b.$2);
                    minPrice.text =
                        active || b.$1 == null ? '' : '${b.$1! ~/ 100}';
                    maxPrice.text =
                        active || b.$2 == null ? '' : '${b.$2! ~/ 100}';
                  }),
                ),
            ]),
            const SizedBox(height: 10),
            Row(children: <Widget>[
              Expanded(
                child: TextField(
                  key: const Key('filter-min-price'),
                  controller: minPrice,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setSheetState(() {}),
                  decoration: const InputDecoration(
                      labelText: 'En az (TL)', hintText: '0'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('filter-max-price'),
                  controller: maxPrice,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setSheetState(() {}),
                  decoration: const InputDecoration(
                      labelText: 'En fazla (TL)', hintText: '2500'),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            _SheetHeader(
                Icons.star_rounded, context.colors.amberText, 'En az puan'),
            const SizedBox(height: 8),
            Row(children: <Widget>[
              for (final (double, String) r in kMarketplaceMinRatings)
                _Chip(
                  label: r.$2,
                  icon: Icons.star_rounded,
                  selected: minRating == r.$1,
                  // Tapping the active chip clears the rating filter.
                  onTap: () => setSheetState(
                      () => minRating = minRating == r.$1 ? null : r.$1),
                ),
            ]),
            const SizedBox(height: 16),
            const _SheetHeader(
                Icons.bolt_rounded, Color(0xFF5BC0EB), 'Yanıt süresi'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final (int, String) r in kMarketplaceResponseTimes)
                ChoiceChip(
                  key: Key('filter-response-${r.$1}'),
                  label: Text(r.$2),
                  selected: maxResponse == r.$1,
                  onSelected: (_) => setSheetState(
                      () => maxResponse = maxResponse == r.$1 ? null : r.$1),
                ),
            ]),
            const SizedBox(height: 16),
            const _SheetHeader(
                Icons.home_work_rounded, Color(0xFFB388FF), 'Çalışma şekli'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final (String, String, IconData) m in kMarketplaceWorkModes)
                ChoiceChip(
                  key: Key('filter-work-${m.$1}'),
                  avatar: Icon(m.$3, size: 16),
                  label: Text(m.$2),
                  selected: workMode == m.$1,
                  onSelected: (_) => setSheetState(
                      () => workMode = workMode == m.$1 ? null : m.$1),
                ),
            ]),
            const SizedBox(height: 4),
            Text('Yerinde veya uzaktan seçince karma çalışanlar da gelir.',
                style:
                    TextStyle(fontSize: 11, color: context.colors.textMuted)),
            const SizedBox(height: 16),
            _SheetHeader(Icons.verified_user_rounded,
                context.colors.accentSecondary, 'Güvence: işçilik garantisi'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final (int, String) w in kMarketplaceWarranties)
                ChoiceChip(
                  key: Key('filter-warranty-${w.$1}'),
                  avatar: const Icon(Icons.verified_user_rounded, size: 16),
                  label: Text(w.$2),
                  selected: minWarranty == w.$1,
                  onSelected: (_) => setSheetState(
                      () => minWarranty = minWarranty == w.$1 ? null : w.$1),
                ),
            ]),
            const SizedBox(height: 16),
            const _SheetHeader(
                Icons.workspace_premium_rounded, Color(0xFFF59E0B), 'Deneyim'),
            const SizedBox(height: 8),
            Row(children: <Widget>[
              SizedBox(
                  width: 96,
                  child: Text('Değerlendirme',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textPrimary))),
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                  for (final (int, String) n in kMarketplaceMinCounts)
                    ChoiceChip(
                      key: Key('filter-reviews-${n.$1}'),
                      label: Text(n.$2),
                      selected: minReviews == n.$1,
                      onSelected: (_) => setSheetState(
                          () => minReviews = minReviews == n.$1 ? null : n.$1),
                    ),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: <Widget>[
              SizedBox(
                  width: 96,
                  child: Text('Tamamlanan iş',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textPrimary))),
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                  for (final (int, String) n in kMarketplaceMinCounts)
                    ChoiceChip(
                      key: Key('filter-hires-${n.$1}'),
                      label: Text(n.$2),
                      selected: minHires == n.$1,
                      onSelected: (_) => setSheetState(
                          () => minHires = minHires == n.$1 ? null : n.$1),
                    ),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            const _SheetHeader(
                Icons.videocam_rounded, Color(0xFFFF8AD1), 'İlan ve katılım'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final (String, String) t in kMarketplaceMediaTypes)
                ChoiceChip(
                  key: Key('filter-media-${t.$1}'),
                  avatar: Icon(
                      t.$1 == 'VIDEO'
                          ? Icons.videocam_rounded
                          : Icons.photo_camera_rounded,
                      size: 16),
                  label: Text(t.$2),
                  selected: mediaType == t.$1,
                  onSelected: (_) => setSheetState(
                      () => mediaType = mediaType == t.$1 ? null : t.$1),
                ),
              for (final (int, String) w in kMarketplaceJoinedWindows)
                ChoiceChip(
                  key: Key('filter-joined-${w.$1}'),
                  avatar: const Icon(Icons.new_releases_rounded, size: 16),
                  label: Text('Yeni: ${w.$2}'),
                  selected: joinedDays == w.$1,
                  onSelected: (_) => setSheetState(
                      () => joinedDays = joinedDays == w.$1 ? null : w.$1),
                ),
            ]),
            const SizedBox(height: 16),
            const _SheetHeader(
                Icons.schedule_rounded, Color(0xFF5BC0EB), 'Durum ve güven'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              FilterChip(
                label: const Text('Şu an açık'),
                selected: onlyOpen,
                onSelected: (bool v) => setSheetState(() => onlyOpen = v),
              ),
              FilterChip(
                key: const Key('filter-duty'),
                label: const Text('7/24 nöbetçi'),
                selected: onlyDuty,
                onSelected: (bool v) => setSheetState(() => onlyDuty = v),
              ),
              FilterChip(
                label: const Text('Onaylı'),
                selected: onlyKyc,
                onSelected: (bool v) => setSheetState(() => onlyKyc = v),
              ),
              FilterChip(
                label: const Text('e-Fatura'),
                selected: onlyEfatura,
                onSelected: (bool v) => setSheetState(() => onlyEfatura = v),
              ),
            ]),
            const SizedBox(height: 16),
            _SheetHeader(
                Icons.swap_vert_rounded, context.colors.textMuted, 'Sırala'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final MarketplaceSort s in MarketplaceSort.values)
                ChoiceChip(
                  key: Key('filter-sort-${s.code}'),
                  avatar: Icon(s.icon, size: 16),
                  label: Text(s.label),
                  selected: sort == s,
                  onSelected: (_) => setSheetState(() => sort = s),
                ),
            ]),
            const SizedBox(height: 20),
            Row(children: <Widget>[
              TextButton(
                onPressed: () {
                  ctl.clearFilters();
                  Navigator.of(ctx).pop();
                },
                child: const Text('Temizle'),
              ),
              const Spacer(),
              FilledButton(
                key: const Key('filter-apply'),
                onPressed: () {
                  final (int?, int?) band = currentBand();
                  final int? lo = band.$1;
                  final int? hi = band.$2;
                  // A reversed range is the user's typo, not an empty result.
                  final bool swap = lo != null && hi != null && lo > hi;
                  ctl.update((MarketplaceSearch s) => s.withArea(area).copyWith(
                        minPriceKurus: swap ? hi : lo,
                        maxPriceKurus: swap ? lo : hi,
                        minRating: minRating,
                        maxResponseMinutes: maxResponse,
                        sort: sort,
                        onlyOpen: onlyOpen,
                        onlyDuty: onlyDuty,
                        onlyKyc: onlyKyc,
                        onlyEfatura: onlyEfatura,
                        workMode: workMode,
                        minWarrantyMonths: minWarranty,
                        minRatingCount: minReviews,
                        minHires: minHires,
                        mediaType: mediaType,
                        joinedWithinDays: joinedDays,
                      ));
                  if (profession != search.profession) {
                    ctl.setProfession(profession);
                  }
                  Navigator.of(ctx).pop();
                },
                child: const Text('Uygula'),
              ),
            ]),
          ],
        )),
      ),
    ),
  );
}

/// UST-150 Ekran 026 (`Sıralama`) modal bottom sheet.
Future<void> _openSortSheet(
    BuildContext context, MarketplaceSearch search, ExploreSearch ctl) {
  final MarketplaceSort selected = search.sort;
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext ctx) => Theme(
      data: rootTheme,
      child: StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Sıralama',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  search.profession != null
                      ? '${search.profession} için eşleşmeler'
                      : 'Eşleşen uzmanlar',
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                for (int i = 0;
                    i < MarketplaceSort.values.length;
                    i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: c.borderSubtle),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      selected == MarketplaceSort.values[i]
                          ? Icons.check_circle_rounded
                          : MarketplaceSort.values[i].icon,
                      color: selected == MarketplaceSort.values[i]
                          ? const Color(0xFF1F6B4E)
                          : c.amberText,
                    ),
                    title: Text(MarketplaceSort.values[i].label,
                        style: TextStyle(
                            fontWeight: FontWeight.w600, color: c.textPrimary)),
                    onTap: () {
                      ctl.setSort(MarketplaceSort.values[i]);
                      Navigator.of(ctx).pop();
                    },
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    ctl.setSort(selected);
                    Navigator.of(ctx).pop();
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('Uygula'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// UST-150 Ekran 029 (`Meslek seç`) modal bottom sheet.
Future<String?> _openProfessionPickerSheet(
    BuildContext context, String? initial) {
  String? selected = initial;
  String query = '';
  final List<String> allProfessions = <String>[
    for (final ProfessionCluster cl in kProfessionClusters) ...cl.professions
  ];
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext ctx) => Theme(
      data: rootTheme,
      child: StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSheetState) {
          final String q = query.trim().toLowerCase();
          final List<String> shown = q.isEmpty
              ? allProfessions.take(8).toList(growable: false)
              : allProfessions
                  .where((String p) => p.toLowerCase().contains(q))
                  .take(8)
                  .toList(growable: false);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Meslek seç',
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary)),
                  const SizedBox(height: 4),
                  Text('Bir uzmanlık alanı ara.',
                      style: TextStyle(color: c.textMuted, fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (String v) => setSheetState(() => query = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Meslek yaz',
                    ),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: c.borderSubtle),
                      itemBuilder: (_, int i) {
                        final String p = shown[i];
                        final bool active = selected == p;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            active
                                ? Icons.check_circle_rounded
                                : Icons.build_outlined,
                            color:
                                active ? const Color(0xFF1F6B4E) : c.amberText,
                          ),
                          title: Text(p,
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: c.textPrimary)),
                          onTap: () =>
                              setSheetState(() => selected = active ? null : p),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(selected ?? ''),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      backgroundColor: c.cta,
                      foregroundColor: c.onCta,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    child: const Text('Seçimi uygula'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Results list
// ---------------------------------------------------------------------------

/// The listing is the signed-in user's own: by the pro's id when the server
/// sent one, else by handle. Nobody asks themselves for a quote.
bool isOwnListing(MarketplaceItem item, AuthUser? me) {
  if (me == null) return false;
  if (item.proUserId != null && me.id > 0) return item.proUserId == me.id;
  final String handle = (me.handle ?? '').replaceFirst('@', '');
  return handle.isNotEmpty && handle == item.handle;
}

const List<MarketplaceItem> kSyntheticExploreItems = <MarketplaceItem>[
  MarketplaceItem(
    id: 'syn-1',
    proUserId: 101,
    coverUrl: 'assets/brand/ustanomi_hero_marangoz.png',
    title: '',
    proName: 'Emre Yılmaz',
    handle: 'emre.marangoz',
    category: 'Marangoz',
    city: 'Konya',
    district: 'Selçuklu',
    distanceKm: 1.8,
    priceKurus: 250000,
    rating: 4.9,
    ratingCount: 86,
    urgencyCode: 'P3_NORMAL',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: false,
    warrantyMonths: 12,
    likesCount: 936,
    hiresCount: 128,
  ),
  MarketplaceItem(
    id: 'syn-2',
    proUserId: 102,
    coverUrl: 'assets/brand/ustanomi_sample_ayse.png',
    title: '',
    proName: 'Ayşe Demir',
    handle: 'ayse.pasta',
    category: 'Pastacı',
    city: 'Konya',
    district: 'Meram',
    distanceKm: 2.5,
    priceKurus: 120000,
    rating: 4.8,
    ratingCount: 54,
    urgencyCode: 'P3_NORMAL',
    workMode: 'WORKSHOP',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: false,
    warrantyMonths: 0,
    likesCount: 640,
    hiresCount: 74,
  ),
  MarketplaceItem(
    id: 'syn-3',
    proUserId: 103,
    coverUrl: 'assets/brand/ustanomi_sample_mehmet.png',
    title: '',
    proName: 'Mehmet Arslan',
    handle: 'mehmet.servis',
    category: 'Teknik servis',
    city: 'Konya',
    district: 'Karatay',
    distanceKm: 3.1,
    priceKurus: 95000,
    rating: 4.9,
    ratingCount: 112,
    urgencyCode: 'P2_HIGH',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: true,
    warrantyMonths: 6,
    likesCount: 820,
    hiresCount: 196,
  ),
  MarketplaceItem(
    id: 'syn-4',
    proUserId: 104,
    coverUrl: 'assets/brand/ustanomi_sample_elif.png',
    title: '',
    proName: 'Elif Kaya',
    handle: 'elif.foto',
    category: 'Fotoğrafçı',
    city: 'Konya',
    district: 'Selçuklu',
    distanceKm: 2.0,
    priceKurus: 320000,
    rating: 4.8,
    ratingCount: 68,
    urgencyCode: 'P3_NORMAL',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: true,
    warrantyMonths: 0,
    likesCount: 710,
    hiresCount: 92,
  ),
];

class _ResultsGrid extends StatelessWidget {
  const _ResultsGrid({required this.items});
  final List<MarketplaceItem> items;

  @override
  Widget build(BuildContext context) {
    final int cols =
        (MediaQuery.sizeOf(context).width / 220).floor().clamp(2, 4);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 16,
          crossAxisSpacing: 12,
          childAspectRatio: 0.74,
        ),
        delegate: SliverChildBuilderDelegate(
          (BuildContext context, int i) {
            final MarketplaceItem item = items[i];
            return EntranceAnimation(
              index: i,
              child: Pressable(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: Key('explore-card-${item.id}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: item.handle.isEmpty
                        ? null
                        : () => context.push('/pro/${item.handle}'),
                    child: _ProGridCard(item: item),
                  ),
                ),
              ),
            );
          },
          childCount: items.length,
        ),
      ),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    final int cols =
        (MediaQuery.sizeOf(context).width / 220).floor().clamp(2, 4);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 16,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        delegate: SliverChildBuilderDelegate(
          (BuildContext _, int __) => Semantics(
            label: 'Ustalar yükleniyor',
            excludeSemantics: true,
            child:
                const ShimmerBox(height: 180, radius: UstanomiTokens.radiusMd),
          ),
          childCount: cols * 2,
        ),
      ),
    );
  }
}

/// Two-column pro card for `023`: photo on top, verified name and
/// category/rating below.
class _ProGridCard extends StatelessWidget {
  const _ProGridCard({required this.item});
  final MarketplaceItem item;

  @override
  Widget build(BuildContext context) {
    final ProfessionCluster? cluster =
        clusterByCode(clusterOfProfession(item.category));
    final String primaryName =
        item.proName.isNotEmpty ? item.proName : item.title;
    final String place = item.district.isNotEmpty ? item.district : item.city;
    return Semantics(
      button: item.handle.isNotEmpty,
      label: '$primaryName, ${item.category}, $place'
          '${item.ratingCount > 0 ? ', puan ${formatRating(item.ratingAvg)}' : ''}'
          '${item.verifiedKyc ? ', onaylı' : ''}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: double.infinity,
                child: Stack(fit: StackFit.expand, children: <Widget>[
                  ColoredBox(
                    color: context.colors.bgElevated,
                    child: Icon(cluster?.icon ?? Icons.handyman_outlined,
                        color: context.colors.textMuted),
                  ),
                  if (item.coverUrl != null)
                    PosterImage(
                        url: item.coverUrl,
                        alignment: Alignment.topCenter,
                        fallback: const SizedBox.shrink()),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: <Widget>[
            Flexible(
              child: Text(
                primaryName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            if (item.verifiedKyc) ...<Widget>[
              const SizedBox(width: 4),
              Icon(Icons.verified_rounded,
                  size: 16, color: context.colors.info),
            ],
          ]),
          const SizedBox(height: 2),
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  item.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colors.textMuted,
                  ),
                ),
              ),
              if (item.ratingCount > 0) ...<Widget>[
                Text(' · ',
                    style: TextStyle(
                        fontSize: 13, color: context.colors.textMuted)),
                Icon(Icons.star_rounded,
                    size: 14, color: context.colors.accentAmber),
                const SizedBox(width: 2),
                Text(
                  formatRating(item.ratingAvg),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textMuted,
                  ),
                ),
              ],
            ],
          ),
          if (item.proName.isNotEmpty && item.title.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: context.colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted)),
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: action!,
            ),
        ]),
      ),
    );
  }
}

/// Filter-sheet section header: a tinted icon in front of the title so the
/// sections read at a glance.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(children: <Widget>[
      Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, size: 14, color: color),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: context.colors.textPrimary)),
      ),
    ]);
  }
}
