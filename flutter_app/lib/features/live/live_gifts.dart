import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/professions.dart';
import 'gift_art.dart';

/// Mirrors includes/live_gifts.php (tests/php/live_gifts_test.php checks the
/// two agree). Icons are Ustanomi's own drawings in assets/gifts/.
const String kUniversalGiftCluster = 'ALL';
const String kLiveGiftsPath = '/live/gifts';
const String kLiveGiftsTitle = 'Hediyeler ve seviyeler';

enum LiveGiftTier { standard, pro, legend }

class LiveGift {
  const LiveGift(this.code, this.cluster, this.title, this.tier, this.coins);
  final String code;
  final String cluster;
  final String title;
  final LiveGiftTier tier;
  final int coins;

  String get asset => 'assets/gifts/${code.toLowerCase()}.svg';
}

const LiveGiftTier _s = LiveGiftTier.standard;
const LiveGiftTier _p = LiveGiftTier.pro;
const LiveGiftTier _l = LiveGiftTier.legend;

const List<LiveGift> kLiveGifts = <LiveGift>[
  LiveGift('THANKS', 'ALL', 'Teşekkürler', _s, 1),
  LiveGift('APPLAUSE', 'ALL', 'Alkış', _s, 5),
  LiveGift('SPIRIT_LEVEL', 'HOME_TECH', 'Su Terazisi', _s, 10),
  LiveGift('GOLDEN_WRENCH', 'HOME_TECH', 'Altın Anahtar', _s, 50),
  LiveGift('THERMAL_LENS', 'HOME_TECH', 'Termal Kamera', _p, 200),
  LiveGift('MASTER_TOOLBOX', 'HOME_TECH', 'Takım Sandığı', _l, 500),
  LiveGift('SPARK_PLUG', 'AUTO_LOGISTICS', 'Buji', _s, 10),
  LiveGift('CERAMIC_ROTOR', 'AUTO_LOGISTICS', 'Seramik Disk', _s, 100),
  LiveGift('TWIN_TURBO', 'AUTO_LOGISTICS', 'Twin Turbo', _p, 400),
  LiveGift('GOLDEN_PISTON', 'AUTO_LOGISTICS', 'Altın Piston', _l, 1000),
  LiveGift('STAGE_MIC', 'EVENTS_MEDIA', 'Sahne Mikrofonu', _s, 10),
  LiveGift('CINEMA_CLAPPER', 'EVENTS_MEDIA', 'Sinema Klaketi', _s, 100),
  LiveGift('GIMBAL_8K', 'EVENTS_MEDIA', '8K Gimbal Lens', _p, 350),
  LiveGift('PRO_DRONE', 'EVENTS_MEDIA', '4K Pro Drone', _l, 800),
  LiveGift('CODE_BRACKETS', 'DIGITAL_AI', 'Kod Parantezi', _s, 10),
  LiveGift('MECH_KEY', 'DIGITAL_AI', 'Mekanik Tuş', _s, 80),
  LiveGift('NEURAL_GPU', 'DIGITAL_AI', 'Nöral GPU Çipi', _p, 300),
  LiveGift('QUANTUM_RACK', 'DIGITAL_AI', 'Kuantum Kabin', _l, 900),
  LiveGift('STYLING_COMB', 'PERSONAL_WELLNESS', 'Şekil Tarağı', _s, 10),
  LiveGift('TITANIUM_SHEARS', 'PERSONAL_WELLNESS', 'Titanyum Makas', _s, 80),
  LiveGift('SAPPHIRE_ELIXIR', 'PERSONAL_WELLNESS', 'Safir Bakım', _p, 250),
  LiveGift('VIP_CROWN', 'PERSONAL_WELLNESS', 'Stil Tacı', _l, 750),
  LiveGift('CHALK_STICK', 'EDUCATION_CONSULT', 'Tebeşir', _s, 10),
  LiveGift('ARCH_COMPASS', 'EDUCATION_CONSULT', 'Mimari Pergel', _s, 80),
  LiveGift('GOLD_FOUNTAIN_PEN', 'EDUCATION_CONSULT', 'Dolma Kalem', _p, 250),
  LiveGift('MASTER_CHARTER', 'EDUCATION_CONSULT', 'Başusta Beratı', _l, 700),
  LiveGift('PAINT_BRUSH', 'ARTS_CREATIVE', 'Fırça', _s, 10),
  LiveGift('GOLDEN_PALETTE', 'ARTS_CREATIVE', 'Altın Palet', _s, 80),
  LiveGift('VELVET_CURTAIN', 'ARTS_CREATIVE', 'Kadife Perde', _p, 300),
  LiveGift('LAUREL_CROWN', 'ARTS_CREATIVE', 'Defne Tacı', _l, 800),
];

/// Gifts on a stream of [cluster]: its own ladder plus the universal ones.
List<LiveGift> liveGiftsForCluster(String cluster) => kLiveGifts
    .where((LiveGift g) =>
        g.cluster == cluster || g.cluster == kUniversalGiftCluster)
    .toList()
  ..sort((LiveGift a, LiveGift b) => a.coins.compareTo(b.coins));

String formatJeton(int coins) {
  final String s = '$coins';
  final StringBuffer b = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '$b jeton';
}

Color _tierColor(BuildContext context, LiveGiftTier t) => switch (t) {
      LiveGiftTier.standard => context.colors.textMuted,
      LiveGiftTier.pro => const Color(0xFF5BC0EB),
      LiveGiftTier.legend => const Color(0xFFF5B700),
    };

class LiveGiftIcon extends StatelessWidget {
  const LiveGiftIcon({super.key, required this.gift, this.size = 56});
  final LiveGift gift;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.string(giftSvg(gift.asset),
      width: size, height: size, semanticsLabel: gift.title);
}

class _GiftTile extends StatelessWidget {
  const _GiftTile(this.gift);
  final LiveGift gift;

  @override
  Widget build(BuildContext context) {
    final Color c = _tierColor(context, gift.tier);
    return Container(
      decoration: BoxDecoration(
        color: context.colors.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: c.withValues(
                alpha: gift.tier == LiveGiftTier.standard ? .25 : .8),
            width: gift.tier == LiveGiftTier.legend ? 2 : 1),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        LiveGiftIcon(gift: gift),
        const SizedBox(height: 6),
        Text(gift.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
        Text(formatJeton(gift.coins), style: TextStyle(color: c, fontSize: 11)),
      ]),
    );
  }
}

/// Preview of the gifts each profession cluster's live streams will offer.
/// Sending opens with the jeton wallet (in-app purchase); nothing is sold here.
class LiveGiftCatalogScreen extends StatefulWidget {
  const LiveGiftCatalogScreen({super.key});

  @override
  State<LiveGiftCatalogScreen> createState() => _LiveGiftCatalogScreenState();
}

class _LiveGiftCatalogScreenState extends State<LiveGiftCatalogScreen> {
  String _cluster = kProfessionClusters.first.code;

  @override
  Widget build(BuildContext context) {
    final List<LiveGift> gifts = liveGiftsForCluster(_cluster);
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text(kLiveGiftsTitle),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: Column(children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
              'Canlı yayında her zaman; paylaşımlarda ise iş kanıtlandıkça: '
              'Bronz (100 beğeni ya da 5 iş) standart, Gümüş (1.000 / 25) pro, '
              'Altın (10.000 / 100) efsane hediyeleri açar. Hediye verilen '
              'uzman %85 alır.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: <Widget>[
              for (final ProfessionCluster c in kProfessionClusters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('gift-cluster-${c.code}'),
                    label: Text(c.label),
                    selected: c.code == _cluster,
                    onSelected: (_) => setState(() => _cluster = c.code),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            padding: const EdgeInsets.all(12),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: .85,
            children: <Widget>[for (final LiveGift g in gifts) _GiftTile(g)],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Text(
              'Jeton satışı (mağaza içi satın alma) açıldığında gönderim '
              'başlar; demo sürümde oyun bakiyesiyle denenir.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        ),
      ]),
    );
  }
}
