import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/ustanomi_domain.dart';
import '../stories/stories_bar.dart';

/// Search query for the marketplace grid.
final NotifierProvider<ExploreQuery, String> exploreQueryProvider =
    NotifierProvider<ExploreQuery, String>(ExploreQuery.new);

class ExploreQuery extends Notifier<String> {
  @override
  String build() => '';
  void set(String q) => state = q;
}

final Provider<List<MarketplaceItem>> exploreResultsProvider =
    Provider<List<MarketplaceItem>>((Ref ref) {
  final String q = ref.watch(exploreQueryProvider);
  return UstanomiDomain.filterMarketplaceListings(
    demoMarketplace,
    MarketplaceFilterCriteria(query: q),
  );
});

class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<MarketplaceItem> items = ref.watch(exploreResultsProvider);
    return SafeArea(
      child: CustomScrollView(slivers: <Widget>[
        const SliverToBoxAdapter(child: StoriesBar()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: SearchBar(
              hintText: 'Usta, hizmet veya şehir ara',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll<double>(0),
              backgroundColor: const WidgetStatePropertyAll<Color>(
                  UstanomiTokens.bgElevated),
              onChanged: ref.read(exploreQueryProvider.notifier).set,
            ),
          ),
        ),
        if (items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
                child: Text('Sonuç bulunamadı',
                    style: TextStyle(color: UstanomiTokens.textMuted))),
          )
        else
          SliverPadding(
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
                  child: Pressable(child: _ExploreTile(item: items[i]))),
            ),
          ),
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

const List<MarketplaceItem> demoMarketplace = <MarketplaceItem>[
  MarketplaceItem(
      id: 'm1',
      title: 'Sigorta panosu yenileme',
      proName: 'Usta Mehmet',
      handle: 'mehmet.elektrik',
      category: 'Elektrik',
      city: 'İstanbul',
      district: 'Kadıköy',
      distanceKm: 2.4,
      priceKurus: 150000,
      rating: 4.9,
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
      proName: 'Usta Ayşe',
      handle: 'ayse.boya',
      category: 'Boya & Badana',
      city: 'Ankara',
      district: 'Çankaya',
      distanceKm: 5.1,
      priceKurus: 420000,
      rating: 4.8,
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
      proName: 'Usta Ali',
      handle: 'ali.tesisat',
      category: 'Tesisat',
      city: 'İzmir',
      district: 'Bornova',
      distanceKm: 3.7,
      priceKurus: 90000,
      rating: 4.7,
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
      proName: 'Usta Zeynep',
      handle: 'zeynep.montaj',
      category: 'Mobilya Montaj',
      city: 'Bursa',
      district: 'Nilüfer',
      distanceKm: 1.2,
      priceKurus: 60000,
      rating: 5.0,
      urgencyCode: 'P3_NORMAL',
      workMode: 'ONSITE',
      scheduleState: 'CLOSED',
      verifiedKyc: true,
      escrowEligible: false,
      corporateInvoice: true,
      warrantyMonths: 12,
      likesCount: 3105,
      hiresCount: 802),
];
