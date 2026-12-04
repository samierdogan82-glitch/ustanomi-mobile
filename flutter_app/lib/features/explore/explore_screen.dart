import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/router.dart' show startQuoteFlow;
import '../../app/theme.dart';
import '../../core/areas.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart' show AuthUser;
import '../feed/poster_image.dart';
import '../reviews/review_models.dart' show formatRating;
import '../stories/stories_bar.dart';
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

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// Category colours for the current theme, from a hue: on dark a bright
/// accent over a deep wash, on light a deep accent over a pale wash.
class _Tones {
  _Tones(BuildContext context, int hue)
      : _hue = hue.toDouble(),
        _dark = _isDark(context);
  final double _hue;
  final bool _dark;

  Color _c(double s, double l) => HSLColor.fromAHSL(1, _hue, s, l).toColor();

  /// Icons, counts and the bubble ring.
  Color get accent => _dark ? _c(0.55, 0.6) : _c(0.6, 0.38);

  /// Second colour of the bubble ring.
  Color get ring => _dark ? _c(0.55, 0.35) : _c(0.55, 0.55);

  /// Card background tint.
  Color get wash => _dark ? _c(0.55, 0.26) : _c(0.7, 0.92);

  /// Bubble fill behind the icon.
  Color get bubble => _dark ? _c(0.5, 0.22) : _c(0.7, 0.92);
}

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
              hintText: 'Hizmet, uzman veya ilçe ara',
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
              backgroundColor:
                  WidgetStatePropertyAll<Color>(context.colors.bgElevated),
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
                recent: ref.watch(recentSearchesProvider),
                onRecent: (RecentSearch r) {
                  ctl.restore(r);
                  showPros();
                },
                onClearRecent: ref.read(recentSearchesProvider.notifier).clear,
                onCity: (String city) {
                  ctl.setArea(Area(city: city));
                  showPros();
                },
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
                      _ResultsList(items: value),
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
                  Icon(Icons.place_rounded,
                      size: 18, color: context.colors.amberText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(area.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: context.colors.textPrimary)),
                  ),
                  Icon(Icons.expand_more_rounded,
                      size: 18, color: context.colors.textMuted),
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
          color: context.colors.bgElevated,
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
                          ? context.colors.accentAmber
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
                                ? context.colors.onAccent
                                : context.colors.textMuted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(t.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: t == tab
                                      ? context.colors.onAccent
                                      : context.colors.textPrimary)),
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
      required this.recent,
      required this.onRecent,
      required this.onClearRecent,
      required this.onCity,
      required this.onCluster,
      required this.onProfession,
      required this.onService});
  final MarketplaceSearch search;
  final List<RecentSearch> recent;
  final ValueChanged<RecentSearch> onRecent;
  final VoidCallback onClearRecent;
  final ValueChanged<String> onCity;
  final ValueChanged<String> onCluster;
  final ValueChanged<String> onProfession;
  final void Function(String profession, String service) onService;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
      sliver: SliverList.list(children: <Widget>[
        // Story-style tray: one bubble per field, like an account strip.
        _ClusterStoryTray(selected: search.cluster, onCluster: onCluster),
        if (recent.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          _SectionTitle('Son aramalar',
              subtitle: 'Kaldığın yerden devam et',
              trailing: TextButton(
                key: const Key('recent-clear'),
                onPressed: onClearRecent,
                child: const Text('Temizle'),
              )),
          _HorizontalChips(children: <Widget>[
            for (final RecentSearch r in recent)
              _PillChip(
                key: Key('recent-${r.label}'),
                icon: Icons.history_rounded,
                label: r.label,
                onTap: () => onRecent(r),
              ),
          ]),
        ],
        const SizedBox(height: 14),
        const _SectionTitle('Ne lazım?',
            subtitle: 'Popüler hizmetler, tek dokunuşla'),
        // Two staggered rows that scroll together, like a hashtag carousel.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final int row in <int>[0, 1])
                Padding(
                  padding: EdgeInsets.only(top: row == 0 ? 0 : 8),
                  child: Row(children: <Widget>[
                    for (final (int i, (String, String) ps)
                        in kPopularServices.indexed)
                      if (i % 2 == row)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _PillChip(
                            key: Key('popular-${ps.$2}'),
                            icon: clusterByCode(clusterOfProfession(ps.$1))
                                    ?.icon ??
                                Icons.handyman_rounded,
                            iconColor: clusterByCode(clusterOfProfession(ps.$1))
                                ?.color(
                                    lightness: _isDark(context) ? 0.65 : 0.4),
                            label: ps.$2,
                            hashtag: true,
                            onTap: () => onService(ps.$1, ps.$2),
                          ),
                        ),
                  ]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Alanlar', subtitle: 'Keşfet gibi gez, uzmana in'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _ClusterMosaic(selected: search.cluster, onCluster: onCluster),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Şehrinde ara',
            subtitle: 'Konum izni gerekmez; ilçeyi sonra seçersin'),
        _HorizontalChips(children: <Widget>[
          for (final String c in kPopularCities)
            _PillChip(
              key: Key('city-chip-$c'),
              icon: Icons.place_rounded,
              iconColor: context.colors.amberText,
              label: c,
              selected: search.city == c,
              onTap: () => onCity(c),
            ),
        ]),
        const SizedBox(height: 20),
        const _SectionTitle('Meslekler', subtitle: 'Alanına göre kaydır'),
        for (final ProfessionCluster c in kProfessionClusters) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: <Widget>[
              _ClusterBubble(cluster: c, size: 30, selected: false),
              const SizedBox(width: 8),
              Expanded(
                child: Text(c.label,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.colors.textPrimary)),
              ),
              TextButton(
                key: Key('cluster-all-${c.code}'),
                onPressed: () => onCluster(c.code),
                style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: const Text('Tümünü gör', style: TextStyle(fontSize: 12)),
              ),
            ]),
          ),
          _HorizontalChips(children: <Widget>[
            for (final String p in c.professions)
              _PillChip(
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

/// Horizontal row of chips with the page's side padding.
class _HorizontalChips extends StatelessWidget {
  const _HorizontalChips({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: <Widget>[
        for (final Widget c in children)
          Padding(padding: const EdgeInsets.only(right: 8), child: c),
      ]),
    );
  }
}

/// Rounded pill used by the social-style sections (hashtag look when
/// [hashtag] is set).
class _PillChip extends StatelessWidget {
  const _PillChip(
      {super.key,
      required this.label,
      required this.onTap,
      this.icon,
      this.iconColor,
      this.selected = false,
      this.hashtag = false});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;
  final bool selected;
  final bool hashtag;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color:
            selected ? context.colors.accentAmber : context.colors.bgElevated,
        shape: StadiumBorder(
            side: selected
                ? BorderSide.none
                : BorderSide(color: context.colors.borderSubtle)),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon,
                    size: 15,
                    color: selected
                        ? context.colors.onAccent
                        : (iconColor ?? context.colors.textMuted)),
                const SizedBox(width: 6),
              ],
              if (hashtag)
                Text('#',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: selected
                            ? context.colors.onAccent
                            : context.colors.amberText)),
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? context.colors.onAccent
                          : context.colors.textPrimary)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Story-tray look: a gradient ring around each field's icon.
class _ClusterStoryTray extends StatelessWidget {
  const _ClusterStoryTray({required this.selected, required this.onCluster});
  final String? selected;
  final ValueChanged<String> onCluster;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(children: <Widget>[
        for (final ProfessionCluster c in kProfessionClusters)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(
              button: true,
              selected: selected == c.code,
              label: '${c.label}: ${c.tagline}',
              excludeSemantics: true,
              child: GestureDetector(
                key: Key('cluster-bubble-${c.code}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onCluster(c.code),
                child: SizedBox(
                  width: 72,
                  child:
                      Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                    _ClusterBubble(
                        cluster: c, size: 60, selected: selected == c.code),
                    const SizedBox(height: 6),
                    Text(c.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: selected == c.code
                                ? context.colors.amberText
                                : context.colors.textPrimary)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _ClusterBubble extends StatelessWidget {
  const _ClusterBubble(
      {required this.cluster, required this.size, required this.selected});
  final ProfessionCluster cluster;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final _Tones tones = _Tones(context, cluster.hue);
    final Color accent = tones.accent;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.045),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: selected
              ? <Color>[context.colors.accentAmber, accent]
              : <Color>[accent, tones.ring],
        ),
      ),
      child: Container(
        padding: EdgeInsets.all(size * 0.045),
        decoration: BoxDecoration(
            shape: BoxShape.circle, color: context.colors.bgPrimary),
        child: DecoratedBox(
          decoration:
              BoxDecoration(shape: BoxShape.circle, color: tones.bubble),
          child: Icon(cluster.icon, size: size * 0.42, color: accent),
        ),
      ),
    );
  }
}

/// Explore-page mosaic: blocks of one tall tile beside two small ones, the
/// tall side alternating, so the six fields read like a media grid.
class _ClusterMosaic extends StatelessWidget {
  const _ClusterMosaic({required this.selected, required this.onCluster});
  final String? selected;
  final ValueChanged<String> onCluster;

  static const double _small = 104;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final List<Widget> blocks = <Widget>[];
    for (int i = 0; i < kProfessionClusters.length; i += 3) {
      final List<ProfessionCluster> trio =
          kProfessionClusters.skip(i).take(3).toList(growable: false);
      if (trio.isEmpty) break;
      final bool tallLeft = (i ~/ 3).isEven;
      final Widget tall = Expanded(
        flex: 3,
        child: SizedBox(
          height: _small * 2 + _gap,
          child: _ClusterCard(
              cluster: trio[0],
              selected: selected == trio[0].code,
              large: true,
              onTap: () => onCluster(trio[0].code)),
        ),
      );
      final Widget stack = Expanded(
        flex: 2,
        child: Column(children: <Widget>[
          for (final (int j, ProfessionCluster c) in trio.skip(1).indexed)
            Padding(
              padding: EdgeInsets.only(top: j == 0 ? 0 : _gap),
              child: SizedBox(
                height: _small,
                child: _ClusterCard(
                    cluster: c,
                    selected: selected == c.code,
                    large: false,
                    onTap: () => onCluster(c.code)),
              ),
            ),
        ]),
      );
      blocks.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: tallLeft
              ? <Widget>[tall, const SizedBox(width: _gap), stack]
              : <Widget>[stack, const SizedBox(width: _gap), tall],
        ),
      ));
    }
    return Column(children: blocks);
  }
}

class _ClusterCard extends StatelessWidget {
  const _ClusterCard(
      {required this.cluster,
      required this.selected,
      required this.onTap,
      this.large = false});
  final ProfessionCluster cluster;
  final bool selected;
  final VoidCallback onTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final _Tones tones = _Tones(context, cluster.hue);
    final Color accent = tones.accent;
    return Semantics(
      button: true,
      label: '${cluster.label}: ${cluster.tagline}',
      excludeSemantics: true,
      child: Pressable(
        child: GestureDetector(
          key: Key('cluster-card-${cluster.code}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                    color: selected ? accent : context.colors.borderSubtle,
                    width: selected ? 1.5 : 1),
                borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    tones.wash,
                    context.colors.bgSurface,
                  ],
                ),
              ),
              child: Stack(children: <Widget>[
                // Watermark icon, like a cover image behind the caption.
                Positioned(
                  right: -8,
                  bottom: large ? -6 : -10,
                  child: Icon(cluster.icon,
                      size: large ? 112 : 64,
                      color: accent.withValues(alpha: 0.16)),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(9)),
                        child: Icon(cluster.icon, size: 18, color: accent),
                      ),
                      const Spacer(),
                      Text(cluster.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: large ? 16 : 13,
                              fontWeight: FontWeight.w800,
                              color: context.colors.textPrimary)),
                      if (large) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(cluster.tagline,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11, color: context.colors.textMuted)),
                      ],
                      const SizedBox(height: 2),
                      Text('${cluster.professions.length} meslek',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accent)),
                    ],
                  ),
                ),
              ]),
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
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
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
    final bool dark = _isDark(context);
    final Color accent =
        HSLColor.fromAHSL(1, hue.toDouble(), 0.6, dark ? 0.6 : 0.38).toColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                border: Border.all(color: context.colors.borderSubtle),
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: <Color>[
                    HSLColor.fromAHSL(1, hue.toDouble(), dark ? 0.5 : 0.7,
                            dark ? 0.2 : 0.93)
                        .toColor(),
                    context.colors.bgSurface,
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
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: context.colors.textPrimary)),
                        const SizedBox(height: 2),
                        Text(subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: context.colors.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: context.colors.textMuted),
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
            labelStyle: TextStyle(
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
            labelStyle: TextStyle(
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
          Icon(Icons.search_off_rounded,
              size: 40, color: context.colors.textMuted),
          const SizedBox(height: 10),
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(children: <Widget>[
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: context.colors.textPrimary)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textMuted)),
              ]),
        ),
        if (trailing != null) trailing!,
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
                color: selected
                    ? context.colors.onAccent
                    : context.colors.textPrimary),
        selected: selected,
        showCheckmark: false,
        visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
        onSelected: onTap == null ? null : (_) => onTap!(),
        selectedColor: context.colors.accentAmber,
        backgroundColor: context.colors.bgElevated,
        side: selected
            ? BorderSide.none
            : BorderSide(color: context.colors.borderSubtle),
        labelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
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

class _ResultsList extends ConsumerWidget {
  const _ResultsList({required this.items});
  final List<MarketplaceItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthUser? me =
        ref.watch(authControllerProvider.select((AuthState a) => a.user));
    return SliverList.separated(
      itemCount: items.length,
      separatorBuilder: (BuildContext context, int _) =>
          Divider(height: 1, indent: 92, color: context.colors.borderSubtle),
      itemBuilder: (BuildContext context, int i) {
        final MarketplaceItem item = items[i];
        return EntranceAnimation(
          index: i,
          child: GestureDetector(
            key: Key('explore-row-${item.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: item.handle.isEmpty
                ? null
                : () => context.push('/pro/${item.handle}'),
            child: Pressable(
              child: _ResultRow(
                item: item,
                onQuote:
                    isOwnListing(item, me) || item.proUserId == null ||
                            item.proUserId! <= 0 ||
                            !item.verifiedKyc
                        ? null
                        : () => startQuoteFlow(
                              context,
                              loggedIn:
                                  ref.read(authControllerProvider).isLoggedIn,
                              serviceTitle: item.title,
                              category: item.category,
                              city: item.city,
                              // Direct hire: server rows carry the owner's id,
                              // demo ones do not (an open request then).
                              proUserId: item.proUserId,
                              handle:
                                  item.handle.isEmpty ? null : item.handle,
                              postId: int.tryParse(item.id),
                            ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      sliver: SliverList.separated(
        itemCount: 6,
        separatorBuilder: (BuildContext _, int __) =>
            const SizedBox(height: 24),
        itemBuilder: (BuildContext _, int __) =>
            const ShimmerBox(height: 64, radius: UstanomiTokens.radiusSm),
      ),
    );
  }
}

/// One result on a full-width row: cover, what is offered, who and where,
/// rating and jobs done; on the right the price and "Teklif al". Colours come
/// from the theme, so the row reads in light and dark.
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.item, this.onQuote});
  final MarketplaceItem item;

  /// Starts a request for this listing; null hides the button (own listing).
  final VoidCallback? onQuote;

  @override
  Widget build(BuildContext context) {
    final ProfessionCluster? cluster =
        clusterByCode(clusterOfProfession(item.category));
    final String place = item.district.isNotEmpty ? item.district : item.city;
    final String who = <String>[
      if (item.handle.isNotEmpty) '@${item.handle}',
      item.category,
      if (place.isNotEmpty) place,
    ].join(' · ');
    final TextStyle muted =
        TextStyle(fontSize: 13, color: context.colors.textMuted);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: <Widget>[
        // The button stays outside this node so a screen reader reaches it.
        Expanded(
          child: Semantics(
            label:
                '${item.title}, ${item.category}, $place, ${UstanomiDomain.formatMoneyFromKurus(item.priceKurus)}'
                '${item.ratingCount > 0 ? ', puan ${formatRating(item.ratingAvg)}' : ''}'
                '${item.verifiedKyc ? ', onaylı' : ''}',
            excludeSemantics: true,
            child: Row(children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  // The placeholder stays underneath: a cover that is still
                  // loading, or cannot be loaded, must not leave a hole.
                  child: Stack(fit: StackFit.expand, children: <Widget>[
                    ColoredBox(
                      color: context.colors.bgElevated,
                      child: Icon(cluster?.icon ?? Icons.handyman_outlined,
                          color: context.colors.textMuted),
                    ),
                    if (item.coverUrl != null)
                      PosterImage(
                          url: item.coverUrl,
                          fallback: const SizedBox.shrink()),
                  ]),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(children: <Widget>[
                      Flexible(
                        child: Text(item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: context.colors.textPrimary)),
                      ),
                      if (item.verifiedKyc) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(Icons.verified,
                            size: 16, color: context.colors.accentPrimary),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(who,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted),
                    const SizedBox(height: 4),
                    // Wraps on narrow phones instead of overflowing.
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (item.ratingCount > 0)
                          Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(Icons.star_rounded,
                                    size: 15,
                                    color: context.colors.accentAmber),
                                const SizedBox(width: 2),
                                Text(formatRating(item.ratingAvg),
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: context.colors.textPrimary)),
                                Text(' (${item.ratingCount})', style: muted),
                              ]),
                        if (item.hiresCount > 0)
                          Text('${item.hiresCount} iş', style: muted),
                        if (item.scheduleState == 'DUTY_24_7')
                          Text('7/24',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: context.colors.accentCoral)),
                      ],
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            // Already part of the row's spoken label.
            ExcludeSemantics(
              child: Text(UstanomiDomain.formatMoneyFromKurus(item.priceKurus),
                  style: UstanomiTokens.tabularMono.copyWith(
                      fontSize: 13, color: context.colors.textPrimary)),
            ),
            if (onQuote != null)
              FilledButton(
                key: Key('explore-quote-${item.id}'),
                onPressed: onQuote,
                style: FilledButton.styleFrom(
                  backgroundColor: context.colors.bgElevated,
                  foregroundColor: context.colors.textPrimary,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(UstanomiTokens.radiusSm)),
                  textStyle: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w800),
                ),
                child: const Text('Teklif al'),
              ),
          ],
        ),
      ]),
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
              style: TextStyle(color: context.colors.textMuted)),
        ),
        if (action != null) action!,
      ]),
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
