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
import '../reviews/review_models.dart' show formatRating;
import '../stories/stories_bar.dart';
import 'area_picker.dart';
import 'marketplace_repository.dart';

export 'marketplace_repository.dart' show demoMarketplace;

/// Debounce applied to typed queries before they hit the server.
const Duration kExploreDebounce = Duration(milliseconds: 350);

/// The three faces of Explore: browse the taxonomy, see the pros that match,
/// or jump in through a ready-made collection.
enum ExploreTab {
  categories('Kategoriler', Icons.grid_view_rounded),
  pros('Uzmanlar', Icons.people_alt_rounded),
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
  ExploreTab build() => ExploreTab.categories;
  void select(ExploreTab tab) => state = tab;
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
    _debounce = Timer(kExploreDebounce, () => state = state.copyWith(query: q));
  }

  void update(MarketplaceSearch Function(MarketplaceSearch s) change) =>
      state = change(state);

  void setCluster(String? cluster) => state = state.withCluster(cluster);
  void setProfession(String? profession) =>
      state = state.withProfession(profession);
  void setService(String? service) => state = state.withService(service);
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
  void applyCollection(ExploreCollection c) =>
      state = c.apply(MarketplaceSearch(
          query: state.query, city: state.city, district: state.district));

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

    Future<void> pickArea() async {
      final Area? a = await showAreaPicker(context, initial: search.area);
      if (a != null) {
        ctl.setArea(a);
      }
    }

    void showPros() => tabs.select(ExploreTab.pros);

    return SafeArea(
      child: CustomScrollView(slivers: <Widget>[
        const SliverToBoxAdapter(child: StoriesBar()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: SearchBar(
              hintText: 'Hizmet, usta veya ilçe ara',
              leading: const Icon(Icons.search),
              trailing: <Widget>[
                if (results.isLoading)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
              elevation: const WidgetStatePropertyAll<double>(0),
              backgroundColor: const WidgetStatePropertyAll<Color>(
                  UstanomiTokens.bgElevated),
              onChanged: (String q) {
                ctl.setQuery(q);
                if (q.trim().isNotEmpty) showPros();
              },
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _AreaBar(
              area: search.area,
              onTap: pickArea,
              onClear: () => ctl.setArea(const Area.all())),
        ),
        SliverToBoxAdapter(child: _TabBar(tab: tab, onSelect: tabs.select)),
        ...switch (tab) {
          ExploreTab.categories => <Widget>[
              _CategoriesTab(
                search: search,
                onCluster: (String code) {
                  ctl.setCluster(code);
                  showPros();
                },
                onProfession: (String p) {
                  ctl.setProfession(p);
                  showPros();
                },
                onService: (String p, String s) {
                  ctl.setProfession(p);
                  ctl.setService(s);
                  showPros();
                },
              ),
            ],
          ExploreTab.quick => <Widget>[
              _QuickTab(
                search: search,
                onCollection: (ExploreCollection c) {
                  ctl.applyCollection(c);
                  showPros();
                },
                onNearMe: () async {
                  await pickArea();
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
              ...switch (results) {
                AsyncValue<List<MarketplaceItem>>(hasValue: true, :final value)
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
                _ => <Widget>[const _SkeletonGrid()],
              },
            ],
        },
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Header: area pill + tabs
// ---------------------------------------------------------------------------

class _AreaBar extends StatelessWidget {
  const _AreaBar(
      {required this.area, required this.onTap, required this.onClear});
  final Area area;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(children: <Widget>[
        Expanded(
          child: Semantics(
            button: true,
            label: 'Bölge: ${area.label}',
            child: InkWell(
              key: const Key('explore-area'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: <Widget>[
                  const Icon(Icons.place_rounded,
                      size: 18, color: UstanomiTokens.accentAmber),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(area.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ),
                  const Icon(Icons.expand_more_rounded,
                      size: 18, color: UstanomiTokens.textMuted),
                ]),
              ),
            ),
          ),
        ),
        if (!area.isAll)
          TextButton(
            key: const Key('explore-area-clear'),
            onPressed: onClear,
            child: const Text(kAllTurkeyLabel),
          ),
      ]),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.onSelect});
  final ExploreTab tab;
  final ValueChanged<ExploreTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: UstanomiTokens.bgElevated,
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        ),
        child: Row(children: <Widget>[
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
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: t == tab
                          ? UstanomiTokens.accentAmber
                          : Colors.transparent,
                      borderRadius:
                          BorderRadius.circular(UstanomiTokens.radiusMd - 4),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(t.icon,
                            size: 16,
                            color: t == tab
                                ? UstanomiTokens.bgPrimary
                                : UstanomiTokens.textMuted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(t.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: t == tab
                                      ? UstanomiTokens.bgPrimary
                                      : Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Kategoriler
// ---------------------------------------------------------------------------

class _CategoriesTab extends StatelessWidget {
  const _CategoriesTab(
      {required this.search,
      required this.onCluster,
      required this.onProfession,
      required this.onService});
  final MarketplaceSearch search;
  final ValueChanged<String> onCluster;
  final ValueChanged<String> onProfession;
  final void Function(String profession, String service) onService;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      sliver: SliverList.list(children: <Widget>[
        const _SectionTitle('Ne lazım?',
            subtitle: 'Bir alan seç, ustaları gör'),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.45,
          ),
          itemCount: kProfessionClusters.length,
          itemBuilder: (BuildContext _, int i) {
            final ProfessionCluster c = kProfessionClusters[i];
            return EntranceAnimation(
              index: i,
              child: _ClusterCard(
                cluster: c,
                selected: search.cluster == c.code,
                onTap: () => onCluster(c.code),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Popüler hizmetler',
            subtitle: 'En çok istenen işler'),
        Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
          for (final (String, String) ps in kPopularServices)
            ActionChip(
              key: Key('popular-${ps.$2}'),
              avatar: Icon(
                  clusterByCode(clusterOfProfession(ps.$1))?.icon ??
                      Icons.handyman_rounded,
                  size: 16,
                  color: clusterByCode(clusterOfProfession(ps.$1))
                      ?.color(lightness: 0.65)),
              label: Text(ps.$2),
              backgroundColor: UstanomiTokens.bgElevated,
              side: BorderSide.none,
              labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white),
              onPressed: () => onService(ps.$1, ps.$2),
            ),
        ]),
        const SizedBox(height: 20),
        _SectionTitle('Tüm meslekler',
            subtitle: 'Alanına göre ${kProfessionClusters.length} grup'),
        for (final ProfessionCluster c in kProfessionClusters) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            child: Row(children: <Widget>[
              Icon(c.icon, size: 16, color: c.color(lightness: 0.65)),
              const SizedBox(width: 6),
              Text(c.label,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ]),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
            for (final String p in c.professions)
              _Chip(
                key: Key('profession-$p'),
                label: p,
                selected: search.profession == p,
                onTap: () => onProfession(p),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _ClusterCard extends StatelessWidget {
  const _ClusterCard(
      {required this.cluster, required this.selected, required this.onTap});
  final ProfessionCluster cluster;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = cluster.color(lightness: 0.6);
    return Semantics(
      button: true,
      label: '${cluster.label}: ${cluster.tagline}',
      excludeSemantics: true,
      child: Pressable(
        child: GestureDetector(
          key: Key('cluster-card-${cluster.code}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
              border: Border.all(
                  color: selected ? accent : UstanomiTokens.borderSubtle,
                  width: selected ? 1.5 : 1),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  cluster.color(saturation: 0.5, lightness: 0.22),
                  UstanomiTokens.bgSurface,
                ],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(cluster.icon, size: 20, color: accent),
                  ),
                  const Spacer(),
                  Text(cluster.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(cluster.tagline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, color: UstanomiTokens.textMuted)),
                  const SizedBox(height: 4),
                  Text('${cluster.professions.length} meslek',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: accent)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hızlı erişim
// ---------------------------------------------------------------------------

class _QuickTab extends StatelessWidget {
  const _QuickTab(
      {required this.search,
      required this.onCollection,
      required this.onNearMe});
  final MarketplaceSearch search;
  final ValueChanged<ExploreCollection> onCollection;
  final VoidCallback onNearMe;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      sliver: SliverList.list(children: <Widget>[
        const _SectionTitle('Tek dokunuşla',
            subtitle: 'Hazır listeler; bölgen ve aramanla birleşir'),
        _CollectionCard(
          key: const Key('collection-NEAR'),
          icon: Icons.near_me_rounded,
          hue: 28,
          title: search.area.isAll ? 'Yakınımda' : search.area.label,
          subtitle: search.area.isAll
              ? 'İlini ve ilçeni seç; konum izni gerekmez'
              : 'Bölgeni değiştir',
          onTap: onNearMe,
        ),
        for (final (int i, ExploreCollection c) in kExploreCollections.indexed)
          EntranceAnimation(
            index: i + 1,
            child: _CollectionCard(
              key: Key('collection-${c.code}'),
              icon: c.icon,
              hue: c.hue,
              title: c.title,
              subtitle: c.subtitle,
              onTap: () => onCollection(c),
            ),
          ),
      ]),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard(
      {super.key,
      required this.icon,
      required this.hue,
      required this.title,
      required this.subtitle,
      required this.onTap});
  final IconData icon;
  final int hue;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent =
        HSLColor.fromAHSL(1, hue.toDouble(), 0.6, 0.6).toColor();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: '$title: $subtitle',
        excludeSemantics: true,
        child: Pressable(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
                border: Border.all(color: UstanomiTokens.borderSubtle),
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: <Color>[
                    HSLColor.fromAHSL(1, hue.toDouble(), 0.5, 0.2).toColor(),
                    UstanomiTokens.bgSurface,
                  ],
                ),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: UstanomiTokens.textMuted)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: UstanomiTokens.textMuted),
                ]),
              ),
            ),
          ),
        ),
      ),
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
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: <Widget>[
          _Chip(
            key: const Key('explore-filter'),
            label: n > 0 ? 'Filtre ($n)' : 'Filtre',
            icon: Icons.tune,
            selected: n > 0,
            onTap: () => _openFilterSheet(context, search, ctl),
          ),
          // Next to "Filtre": with six clusters the row runs off-screen.
          PopupMenuButton<MarketplaceSort>(
            tooltip: 'Sırala',
            initialValue: search.sort,
            onSelected: ctl.setSort,
            itemBuilder: (BuildContext _) => <PopupMenuEntry<MarketplaceSort>>[
              for (final MarketplaceSort s in MarketplaceSort.values)
                PopupMenuItem<MarketplaceSort>(
                  value: s,
                  child: Row(children: <Widget>[
                    Icon(s.icon, size: 18),
                    const SizedBox(width: 10),
                    Text(s.label),
                  ]),
                ),
            ],
            child: _Chip(
                label: search.sort.label,
                icon: Icons.swap_vert,
                selected: search.sort != MarketplaceSort.trending),
          ),
          for (final (String?, String) c in kMarketplaceClusters)
            _Chip(
              label: c.$2,
              icon: c.$1 == null ? null : clusterByCode(c.$1!)?.icon,
              selected: search.cluster == c.$1,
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
            deleteIconColor: UstanomiTokens.textMuted,
            deleteButtonTooltipMessage: 'Kaldır',
            backgroundColor: UstanomiTokens.accentAmber.withValues(alpha: 0.12),
            side: BorderSide.none,
            labelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: UstanomiTokens.accentAmber),
            visualDensity: VisualDensity.compact,
          ),
        if (chips.length > 1)
          ActionChip(
            key: const Key('explore-clear-all'),
            label: const Text('Temizle'),
            onPressed: ctl.clearFilters,
            backgroundColor: UstanomiTokens.bgElevated,
            side: BorderSide.none,
            labelStyle: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
            visualDensity: VisualDensity.compact,
          ),
      ]),
    );
  }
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
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: UstanomiTokens.textMuted),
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
          const Icon(Icons.search_off_rounded,
              size: 40, color: UstanomiTokens.textMuted),
          const SizedBox(height: 10),
          const Text('Sonuç bulunamadı',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
          const SizedBox(height: 6),
          Text(
            !search.area.isAll
                ? 'Bu bölgede eşleşen usta yok. Aramayı genişlet ya da talep aç; ustalar sana teklif versin.'
                : 'Filtreleri gevşet ya da talep aç; ustalar sana teklif versin.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: UstanomiTokens.textMuted),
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white)),
            if (subtitle != null)
              Text(subtitle!,
                  style: const TextStyle(
                      fontSize: 12, color: UstanomiTokens.textMuted)),
          ]),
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
                color: selected ? UstanomiTokens.accentAmber : Colors.white),
        selected: selected,
        showCheckmark: false,
        visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
        onSelected: onTap == null ? null : (_) => onTap!(),
        selectedColor: UstanomiTokens.accentAmber.withValues(alpha: 0.25),
        backgroundColor: UstanomiTokens.bgElevated,
        side: selected
            ? BorderSide(
                color: UstanomiTokens.accentAmber.withValues(alpha: 0.6))
            : BorderSide.none,
        labelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? UstanomiTokens.accentAmber : Colors.white),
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
  const TextStyle label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.3,
      color: UstanomiTokens.textMuted);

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
    backgroundColor: UstanomiTokens.bgSurface,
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
            const Text('Bölge', style: label),
            const SizedBox(height: 6),
            Material(
              color: UstanomiTokens.bgElevated,
              borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
              child: ListTile(
                key: const Key('filter-city'),
                dense: true,
                leading: const Icon(Icons.place_rounded,
                    color: UstanomiTokens.accentAmber),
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
            const SizedBox(height: 16),
            const Text('Fiyat aralığı (başlangıç fiyatı)', style: label),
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
            const Text('En az puan', style: label),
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
            const Text('Yanıt süresi', style: label),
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
            const Text('Durum ve güven', style: label),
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
            const Text('Sırala', style: label),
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
                      ));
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

// ---------------------------------------------------------------------------
// Results grid
// ---------------------------------------------------------------------------

class _ResultsGrid extends StatelessWidget {
  const _ResultsGrid({required this.items});
  final List<MarketplaceItem> items;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.all(2),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          childAspectRatio: 9 / 14,
        ),
        itemCount: items.length,
        itemBuilder: (BuildContext context, int i) => EntranceAnimation(
          index: i,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: items[i].handle.isEmpty
                ? null
                : () => context.push('/pro/${items[i].handle}'),
            child: Pressable(child: _ExploreTile(item: items[i])),
          ),
        ),
      ),
    );
  }
}

class _SkeletonGrid extends StatelessWidget {
  const _SkeletonGrid();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.all(2),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          childAspectRatio: 9 / 14,
        ),
        itemCount: 9,
        itemBuilder: (BuildContext _, int __) =>
            const ShimmerBox(height: 200, radius: 0),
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
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: UstanomiTokens.textMuted)),
        ),
        if (action != null) action!,
      ]),
    );
  }
}

class _ExploreTile extends StatelessWidget {
  const _ExploreTile({required this.item});
  final MarketplaceItem item;

  @override
  Widget build(BuildContext context) {
    final ProfessionCluster? cluster =
        clusterByCode(clusterOfProfession(item.category));
    final int hue = cluster?.hue ?? item.category.hashCode % 360;
    final String place = item.district.isNotEmpty ? item.district : item.city;
    final int minutes = DemoMarketplaceRepository.responseMinutesOf(item);
    return Semantics(
      label:
          '${item.title}, ${item.category}, $place, ${UstanomiDomain.formatMoneyFromKurus(item.priceKurus)}'
          '${item.ratingCount > 0 ? ', puan ${formatRating(item.ratingAvg)}' : ''}'
          '${item.verifiedKyc ? ', onaylı' : ''}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              HSLColor.fromAHSL(1, hue.toDouble(), 0.45, 0.30).toColor(),
              UstanomiTokens.bgSurface,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(children: <Widget>[
                const Icon(Icons.favorite, size: 12, color: Colors.white70),
                const SizedBox(width: 3),
                Text('${item.likesCount}',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white70)),
                if (item.ratingCount > 0) ...<Widget>[
                  const SizedBox(width: 8),
                  const Icon(Icons.star_rounded,
                      size: 13, color: UstanomiTokens.accentAmber),
                  const SizedBox(width: 2),
                  Text(formatRating(item.ratingAvg),
                      style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          fontWeight: FontWeight.w700)),
                ],
                const Spacer(),
                if (item.verifiedKyc)
                  const Icon(Icons.verified,
                      size: 13, color: UstanomiTokens.accentAmber),
              ]),
              if (item.scheduleState == 'DUTY_24_7')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                        color:
                            UstanomiTokens.accentCoral.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(6)),
                    child: const Text('7/24',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                  ),
                ),
              const Spacer(),
              Text(item.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11,
                      color: UstanomiTokens.accentAmber,
                      fontWeight: FontWeight.w700)),
              Text(item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Row(children: <Widget>[
                const Icon(Icons.place_rounded,
                    size: 11, color: Colors.white70),
                const SizedBox(width: 2),
                Expanded(
                  child: Text(place,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 10, color: Colors.white70)),
                ),
                if (minutes > 0) ...<Widget>[
                  const Icon(Icons.bolt_rounded,
                      size: 11, color: Colors.white70),
                  Text('$minutes dk',
                      style:
                          const TextStyle(fontSize: 10, color: Colors.white70)),
                ],
              ]),
              const SizedBox(height: 2),
              Row(children: <Widget>[
                Expanded(
                  child: Text(
                      UstanomiDomain.formatMoneyFromKurus(item.priceKurus),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UstanomiTokens.tabularMono.copyWith(fontSize: 12)),
                ),
                if (item.corporateInvoice)
                  const Icon(Icons.receipt_long_rounded,
                      size: 12, color: Colors.white70),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
