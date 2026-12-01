import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_client.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/ustanomi_domain.dart';
import '../requests/lead_models.dart' show kLeadCities;
import '../reviews/review_models.dart' show formatRating;
import '../stories/stories_bar.dart';
import 'marketplace_repository.dart';

export 'marketplace_repository.dart' show demoMarketplace;

/// Debounce applied to typed queries before they hit the server.
const Duration kExploreDebounce = Duration(milliseconds: 350);

/// The current marketplace search (query + filters + sort).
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

  void setCluster(String? cluster) => state = state.copyWith(cluster: cluster);
  void toggleOpen() => state = state.copyWith(onlyOpen: !state.onlyOpen);
  void toggleKyc() => state = state.copyWith(onlyKyc: !state.onlyKyc);
  void setSort(MarketplaceSort sort) => state = state.copyWith(sort: sort);
  void setCity(String? city) =>
      state = state.copyWith(city: (city ?? '').trim().isEmpty ? null : city);
  void setMaxPriceKurus(int? kurus) =>
      state = state.copyWith(maxPriceKurus: kurus);
  void setMinRating(double? rating) =>
      state = state.copyWith(minRating: rating);

  /// The "Açık / Onaylı / e-Fatura" switches of the filter sheet at once.
  void setFlags(
          {required bool onlyOpen,
          required bool onlyKyc,
          required bool onlyEfatura}) =>
      state = state.copyWith(
          onlyOpen: onlyOpen, onlyKyc: onlyKyc, onlyEfatura: onlyEfatura);
  void clearFilters() =>
      state = MarketplaceSearch(query: state.query, sort: state.sort);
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
    return SafeArea(
      child: CustomScrollView(slivers: <Widget>[
        const SliverToBoxAdapter(child: StoriesBar()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: SearchBar(
              hintText: 'Uzman, hizmet veya şehir ara',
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
              onChanged: ctl.setQuery,
            ),
          ),
        ),
        SliverToBoxAdapter(child: _FilterRow(search: search, ctl: ctl)),
        ...switch (results) {
          AsyncValue<List<MarketplaceItem>>(hasValue: true, :final value)
              when value != null =>
            <Widget>[_ResultsGrid(items: value)],
          AsyncValue<List<MarketplaceItem>>(hasError: true, :final error) =>
            <Widget>[
              SliverFillRemaining(
                hasScrollBody: false,
                child: _Message(
                  text: 'Arama yapılamadı: ${userMessage(error)}',
                  action: TextButton(
                    onPressed: () => ref.invalidate(exploreResultsProvider),
                    child: const Text('Tekrar dene'),
                  ),
                ),
              ),
            ],
          _ => <Widget>[const _SkeletonGrid()],
        },
      ]),
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.search, required this.ctl});
  final MarketplaceSearch search;
  final ExploreSearch ctl;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: <Widget>[
          _Chip(
            label: search.hasFilters ? 'Filtre •' : 'Filtre',
            icon: Icons.tune,
            selected: search.hasFilters,
            onTap: () => _openFilterSheet(context, search, ctl),
          ),
          // Next to "Filtre": with six clusters the row runs off-screen.
          PopupMenuButton<MarketplaceSort>(
            tooltip: 'Sırala',
            initialValue: search.sort,
            onSelected: ctl.setSort,
            itemBuilder: (BuildContext _) => <PopupMenuEntry<MarketplaceSort>>[
              for (final MarketplaceSort s in MarketplaceSort.values)
                PopupMenuItem<MarketplaceSort>(value: s, child: Text(s.label)),
            ],
            child: _Chip(
                label: search.sort.label,
                icon: Icons.swap_vert,
                selected: search.sort != MarketplaceSort.trending),
          ),
          for (final (String?, String) c in kMarketplaceClusters)
            _Chip(
              label: c.$2,
              selected: search.cluster == c.$1,
              onTap: () => ctl.setCluster(c.$1),
            ),
          _Chip(
              label: 'Şu an açık',
              selected: search.onlyOpen,
              onTap: ctl.toggleOpen),
          _Chip(
              label: 'Onaylı uzman',
              selected: search.onlyKyc,
              onTap: ctl.toggleKyc),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
      {required this.label, required this.selected, this.icon, this.onTap});
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        avatar: icon == null ? null : Icon(icon, size: 16),
        selected: selected,
        showCheckmark: false,
        onSelected: onTap == null ? null : (_) => onTap!(),
        selectedColor: UstanomiTokens.accentAmber.withValues(alpha: 0.25),
        backgroundColor: UstanomiTokens.bgElevated,
        side: BorderSide.none,
        labelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? UstanomiTokens.accentAmber : Colors.white),
      ),
    );
  }
}

Future<void> _openFilterSheet(
    BuildContext context, MarketplaceSearch search, ExploreSearch ctl) {
  String? city = search.city;
  final TextEditingController maxPrice = TextEditingController(
      text: search.maxPriceKurus == null
          ? ''
          : '${search.maxPriceKurus! ~/ 100}');
  double? minRating = search.minRating;
  MarketplaceSort sort = search.sort;
  bool onlyOpen = search.onlyOpen;
  bool onlyKyc = search.onlyKyc;
  bool onlyEfatura = search.onlyEfatura;
  const TextStyle label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: UstanomiTokens.textMuted);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext ctx) => StatefulBuilder(
      builder: (BuildContext ctx, StateSetter setSheetState) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 16, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Filtrele',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const Key('filter-city'),
              initialValue: kLeadCities.contains(city) ? city : null,
              decoration: const InputDecoration(labelText: 'Şehir'),
              items: <DropdownMenuItem<String?>>[
                const DropdownMenuItem<String?>(
                    value: null, child: Text('Tüm şehirler')),
                for (final String c in kLeadCities)
                  DropdownMenuItem<String?>(value: c, child: Text(c)),
              ],
              onChanged: (String? v) => setSheetState(() => city = v),
            ),
            const SizedBox(height: 16),
            const Text('Sırala', style: label),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (final MarketplaceSort s in MarketplaceSort.values)
                ChoiceChip(
                  key: Key('filter-sort-${s.code}'),
                  label: Text(s.label),
                  selected: sort == s,
                  onSelected: (_) => setSheetState(() => sort = s),
                ),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              FilterChip(
                label: const Text('Şu an açık'),
                selected: onlyOpen,
                onSelected: (bool v) => setSheetState(() => onlyOpen = v),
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
            const SizedBox(height: 12),
            TextField(
              controller: maxPrice,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'En fazla fiyat (TL)', hintText: '2500'),
            ),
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
                onPressed: () {
                  ctl.setCity(city);
                  final int? tl = int.tryParse(maxPrice.text.trim());
                  ctl.setMaxPriceKurus(tl == null || tl <= 0 ? null : tl * 100);
                  ctl.setMinRating(minRating);
                  ctl.setSort(sort);
                  ctl.setFlags(
                      onlyOpen: onlyOpen,
                      onlyKyc: onlyKyc,
                      onlyEfatura: onlyEfatura);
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

class _ResultsGrid extends StatelessWidget {
  const _ResultsGrid({required this.items});
  final List<MarketplaceItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SliverFillRemaining(
          hasScrollBody: false, child: _Message(text: 'Sonuç bulunamadı'));
    }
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
    final int hue = item.category.hashCode % 360;
    return DecoratedBox(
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
                  style: const TextStyle(fontSize: 11, color: Colors.white70)),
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
            const Spacer(),
            Text(item.category,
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
            Text(UstanomiDomain.formatMoneyFromKurus(item.priceKurus),
                style: UstanomiTokens.tabularMono.copyWith(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
