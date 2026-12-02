import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../feed/feed_models.dart';
import '../live/live_gifts.dart';

/// Gifts on showcase posts: a post receives gifts once the work behind it is
/// proven. Mirrors includes/post_gifts.php (tests/php/post_gifts_test.php
/// checks the thresholds agree): the level comes from the post's likes OR the
/// pro's finished jobs, only a verified pro can receive, and each level
/// unlocks a tier of the live-gift ladder of the post's field.
enum PostGiftLevel {
  bronze('BRONZE', 'Bronz', 100, 5, Color(0xFFCD7F32),
      <LiveGiftTier>{LiveGiftTier.standard}),
  silver('SILVER', 'Gümüş', 1000, 25, Color(0xFFC0C8D2),
      <LiveGiftTier>{LiveGiftTier.standard, LiveGiftTier.pro}),
  gold('GOLD', 'Altın', 10000, 100, Color(0xFFF5B700), <LiveGiftTier>{
    LiveGiftTier.standard,
    LiveGiftTier.pro,
    LiveGiftTier.legend
  });

  const PostGiftLevel(
      this.code, this.label, this.likes, this.jobs, this.color, this.tiers);
  final String code;
  final String label;

  /// Either threshold reaches the level.
  final int likes;
  final int jobs;
  final Color color;
  final Set<LiveGiftTier> tiers;

  PostGiftLevel? get next => switch (this) {
        PostGiftLevel.bronze => PostGiftLevel.silver,
        PostGiftLevel.silver => PostGiftLevel.gold,
        PostGiftLevel.gold => null,
      };
}

const String kPostGiftPath = '/api/post_gift.php';

/// Build-time switch for production: with a server configured the gift
/// button shows only when `USTANOMI_GIFTS=true` (the jeton wallet is not
/// sold yet). The demo always shows it with a play balance.
const bool kGiftsEnabled = bool.fromEnvironment('USTANOMI_GIFTS');

/// Demo play balance (no money anywhere): enough for a few legend gifts.
const int kDemoGiftBalance = 2000;

PostGiftLevel? postGiftLevelFromCode(String? code) {
  for (final PostGiftLevel l in PostGiftLevel.values) {
    if (l.code == code) return l;
  }
  return null;
}

/// Level a post earns; null = not yet (or pro not verified).
PostGiftLevel? postGiftLevelFor(
    {required int likes, required int jobs, required bool verified}) {
  if (!verified) return null;
  PostGiftLevel? level;
  for (final PostGiftLevel l in PostGiftLevel.values) {
    if (likes >= l.likes || jobs >= l.jobs) level = l;
  }
  return level;
}

/// Lowest level that unlocks a gift tier.
PostGiftLevel unlockLevelOf(LiveGiftTier tier) => switch (tier) {
      LiveGiftTier.standard => PostGiftLevel.bronze,
      LiveGiftTier.pro => PostGiftLevel.silver,
      LiveGiftTier.legend => PostGiftLevel.gold,
    };

/// What the gift sheet shows for one post.
class PostGiftInfo {
  const PostGiftInfo({
    required this.postId,
    required this.cluster,
    required this.level,
    required this.likesToNext,
    required this.jobsToNext,
    required this.verifiedRequired,
    required this.totalGiftCoins,
    required this.sendingEnabled,
    this.balanceCoins,
  });
  final String postId;
  final String cluster;
  final PostGiftLevel? level;
  final int likesToNext;
  final int jobsToNext;
  final bool verifiedRequired;
  final int totalGiftCoins;

  /// False while the jeton wallet does not exist (server says so).
  final bool sendingEnabled;

  /// Demo only: the play balance left; null with a real server.
  final int? balanceCoins;

  PostGiftLevel? get nextLevel =>
      level == null ? PostGiftLevel.bronze : level!.next;

  /// The field's ladder, cheapest first; [isUnlocked] tells per gift.
  List<LiveGift> get gifts => liveGiftsForCluster(cluster);

  bool isUnlocked(LiveGift g) => level != null && level!.tiers.contains(g.tier);

  /// "Bronz için 60 beğeni ya da 4 iş daha" (null at the top).
  String? get nextHint {
    final PostGiftLevel? n = nextLevel;
    if (n == null) return null;
    if (verifiedRequired) {
      return 'Hediye alması için profilin kimlik onayından geçmesi gerekir.';
    }
    final List<String> parts = <String>[
      if (likesToNext > 0) '$likesToNext beğeni',
      if (jobsToNext > 0) '$jobsToNext tamamlanan iş',
    ];
    return '${n.label} seviye için ${parts.join(' ya da ')} daha.';
  }

  static PostGiftInfo fromJson(Map<String, Object?> j) {
    int i(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    return PostGiftInfo(
      postId: '${j['postId'] ?? ''}',
      cluster: '${j['clusterCode'] ?? 'HOME_TECH'}',
      level: postGiftLevelFromCode(j['level'] as String?),
      likesToNext: i('likesToNext'),
      jobsToNext: i('jobsToNext'),
      verifiedRequired: j['verifiedRequired'] == true,
      totalGiftCoins: i('totalGiftCoins'),
      sendingEnabled: j['sendingEnabled'] == true,
    );
  }
}

class PostGiftReceipt {
  const PostGiftReceipt(
      {required this.giftTitle,
      required this.quantity,
      required this.totalCoins,
      required this.creatorNetKurus});
  final String giftTitle;
  final int quantity;
  final int totalCoins;
  final int creatorNetKurus;
}

abstract interface class GiftsRepository {
  Future<PostGiftInfo> info(FeedVideo post);
  Future<PostGiftReceipt> send(FeedVideo post, LiveGift gift, int quantity);
}

class ApiGiftsRepository implements GiftsRepository {
  ApiGiftsRepository(this._api);
  final ApiClient _api;

  @override
  Future<PostGiftInfo> info(FeedVideo post) async {
    final Object? r = await _api
        .get(kPostGiftPath, query: <String, Object?>{'postId': post.id});
    return PostGiftInfo.fromJson(
        (r as Map<Object?, Object?>).cast<String, Object?>());
  }

  @override
  Future<PostGiftReceipt> send(
      FeedVideo post, LiveGift gift, int quantity) async {
    final Object? r = await _api.post(kPostGiftPath, <String, Object?>{
      'postId': int.tryParse(post.id) ?? post.id,
      'giftCode': gift.code,
      'quantity': quantity,
    });
    final Map<String, Object?> m =
        (r as Map<Object?, Object?>).cast<String, Object?>();
    return PostGiftReceipt(
      giftTitle: '${m['giftTitle'] ?? gift.title}',
      quantity: int.tryParse('${m['quantity'] ?? quantity}') ?? quantity,
      totalCoins: int.tryParse('${m['totalCoins'] ?? 0}') ?? 0,
      creatorNetKurus:
          ((double.tryParse('${m['creatorNetTl'] ?? 0}') ?? 0) * 100).round(),
    );
  }
}

/// Demo: a play wallet in memory, the level from the clip's likes (demo
/// pros have no job count), coins kept per post. No money anywhere.
class DemoGiftsRepository implements GiftsRepository {
  int balance = kDemoGiftBalance;
  final Map<String, int> _coinsByPost = <String, int>{};

  int coinsOf(String postId) => _coinsByPost[postId] ?? 0;

  @override
  Future<PostGiftInfo> info(FeedVideo post) async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final PostGiftLevel? level = postGiftLevelFor(
        likes: post.likesCount, jobs: 0, verified: post.verifiedKyc);
    final PostGiftLevel? next =
        level == null ? PostGiftLevel.bronze : level.next;
    return PostGiftInfo(
      postId: post.id,
      cluster: clusterOfProfession(post.category),
      level: level,
      likesToNext:
          next == null ? 0 : (next.likes - post.likesCount).clamp(0, 1 << 30),
      jobsToNext: next == null ? 0 : next.jobs,
      verifiedRequired: !post.verifiedKyc,
      totalGiftCoins: coinsOf(post.id),
      sendingEnabled: true,
      balanceCoins: balance,
    );
  }

  @override
  Future<PostGiftReceipt> send(
      FeedVideo post, LiveGift gift, int quantity) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final PostGiftInfo i = await info(post);
    if (!i.isUnlocked(gift)) {
      throw ApiException(
          'Bu hediye bu paylaşımın seviyesinde henüz açık değil.',
          statusCode: 400,
          errorCode: 'POST_GIFT_LOCKED');
    }
    final int coins = gift.coins * quantity;
    if (coins > balance) {
      throw ApiException('Demo bakiyen yetersiz.',
          statusCode: 402, errorCode: 'INSUFFICIENT_BALANCE');
    }
    balance -= coins;
    _coinsByPost[post.id] = coinsOf(post.id) + coins;
    // Same split as the server: 15% platform fee, rounded half up.
    final int gross = coins * 50;
    final int fee = (gross * 1500 + 5000) ~/ 10000;
    return PostGiftReceipt(
        giftTitle: gift.title,
        quantity: quantity,
        totalCoins: coins,
        creatorNetKurus: gross - fee);
  }
}

final Provider<GiftsRepository> giftsRepositoryProvider =
    Provider<GiftsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiGiftsRepository(api) : DemoGiftsRepository();
});

/// Whether gift UI shows at all: always in the demo, behind the flag on a
/// real server.
final Provider<bool> giftsVisibleProvider = Provider<bool>(
    (Ref ref) => !ref.watch(apiClientProvider).isConfigured || kGiftsEnabled);

/// Small "✦ Gümüş" pill next to the post's category.
class PostGiftLevelBadge extends StatelessWidget {
  const PostGiftLevelBadge(
      {super.key, required this.level, this.compact = false});
  final PostGiftLevel level;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${level.label} seviye: hediye alabilir',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 7, vertical: 2),
        decoration: BoxDecoration(
          color: level.color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: level.color.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Icon(Icons.auto_awesome_rounded,
              size: compact ? 10 : 12, color: level.color),
          const SizedBox(width: 3),
          Text(level.label,
              style: TextStyle(
                  fontSize: compact ? 10 : 11,
                  fontWeight: FontWeight.w800,
                  color: level.color)),
        ]),
      ),
    );
  }
}

/// Opens the gift sheet for [post]; returns after it closes.
Future<void> showGiftSheet(BuildContext context, FeedVideo post) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: UstanomiTokens.bgSurface,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(UstanomiTokens.radiusLg))),
    builder: (BuildContext _) => GiftSheet(post: post),
  );
}

class GiftSheet extends ConsumerStatefulWidget {
  const GiftSheet({super.key, required this.post});
  final FeedVideo post;

  @override
  ConsumerState<GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends ConsumerState<GiftSheet> {
  late Future<PostGiftInfo> _info;
  LiveGift? _picked;
  int _quantity = 1;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _info = ref.read(giftsRepositoryProvider).info(widget.post);
  }

  Future<void> _send(PostGiftInfo info) async {
    final LiveGift? g = _picked;
    if (g == null || _sending) return;
    setState(() => _sending = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState nav = Navigator.of(context);
    try {
      final PostGiftReceipt r = await ref
          .read(giftsRepositoryProvider)
          .send(widget.post, g, _quantity);
      final String net =
          '${(r.creatorNetKurus / 100).toStringAsFixed(2).replaceAll('.', ',')} ₺';
      messenger.showSnackBar(SnackBar(
          content: Text(
              '${r.quantity}× ${r.giftTitle} gönderildi · @${widget.post.handle} net $net')));
      nav.pop();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) {
        setState(() {
          _sending = false;
          _info = ref.read(giftsRepositoryProvider).info(widget.post);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    return SizedBox(
      height: maxHeight,
      child: FutureBuilder<PostGiftInfo>(
        future: _info,
        builder: (BuildContext context, AsyncSnapshot<PostGiftInfo> snap) {
          if (snap.hasError) {
            return _Centered(
              text: userMessage(snap.error!),
              action: TextButton(
                onPressed: () => setState(() => _info =
                    ref.read(giftsRepositoryProvider).info(widget.post)),
                child: const Text('Tekrar dene'),
              ),
            );
          }
          final PostGiftInfo? info = snap.data;
          if (info == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return _body(context, info);
        },
      ),
    );
  }

  Widget _body(BuildContext context, PostGiftInfo info) {
    final PostGiftLevel? level = info.level;
    final ProfessionCluster? cluster = clusterByCode(info.cluster);
    final bool canSend = level != null && info.sendingEnabled;
    final int cost = (_picked?.coins ?? 0) * _quantity;
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
            child: Row(children: <Widget>[
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(children: <Widget>[
                        const Text('Hediye gönder',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        if (level != null) PostGiftLevelBadge(level: level),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                          '@${widget.post.handle} · ${cluster?.label ?? widget.post.category}',
                          style: const TextStyle(
                              fontSize: 12, color: UstanomiTokens.textMuted)),
                    ]),
              ),
              IconButton(
                  tooltip: 'Kapat',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: _LevelLadder(current: level),
          ),
          if (info.nextHint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(info.nextHint!,
                  key: const Key('gift-next-hint'),
                  style: const TextStyle(
                      fontSize: 12, color: UstanomiTokens.textMuted)),
            ),
          if (level == null)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(
                  'Hediyeler beğeni veya tamamlanan iş sayısıyla açılır; canlı yayında ise her zaman açık.',
                  style:
                      TextStyle(fontSize: 12, color: UstanomiTokens.textMuted)),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.count(
              crossAxisCount: 3,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: .82,
              children: <Widget>[
                for (final LiveGift g in info.gifts)
                  _GiftChoice(
                    gift: g,
                    unlocked: info.isUnlocked(g),
                    selected: _picked?.code == g.code,
                    onTap: () => setState(() => _picked = g),
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                20, 8, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(children: <Widget>[
                    const Text('Adet',
                        style: TextStyle(
                            fontSize: 12, color: UstanomiTokens.textMuted)),
                    const SizedBox(width: 10),
                    for (final int q in <int>[1, 5, 10])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('gift-qty-$q'),
                          label: Text('$q'),
                          selected: _quantity == q,
                          onSelected: (_) => setState(() => _quantity = q),
                        ),
                      ),
                    const Spacer(),
                    if (info.balanceCoins != null)
                      Flexible(
                        child: Text(
                            'Demo bakiye: ${formatJeton(info.balanceCoins!)}',
                            key: const Key('gift-balance'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                                fontSize: 11, color: UstanomiTokens.textMuted)),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const Key('gift-send'),
                    onPressed: canSend && _picked != null && !_sending
                        ? () => _send(info)
                        : null,
                    icon: const Icon(Icons.card_giftcard_rounded),
                    label: Text(_picked == null
                        ? 'Bir hediye seç'
                        : 'Gönder · ${formatJeton(cost)}'),
                  ),
                  if (level != null && !info.sendingEnabled)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                          'Jeton cüzdanı mağaza içi satın alma ile açıldığında gönderim başlar.',
                          key: Key('gift-wallet-soon'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 11, color: UstanomiTokens.textMuted)),
                    ),
                ]),
          ),
        ]);
  }
}

class _LevelLadder extends StatelessWidget {
  const _LevelLadder({required this.current});
  final PostGiftLevel? current;

  @override
  Widget build(BuildContext context) {
    return Row(children: <Widget>[
      for (final PostGiftLevel l in PostGiftLevel.values) ...<Widget>[
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            decoration: BoxDecoration(
              color: l == current
                  ? l.color.withValues(alpha: 0.18)
                  : UstanomiTokens.bgElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: l == current ? l.color : UstanomiTokens.borderSubtle),
            ),
            child: Column(children: <Widget>[
              Icon(Icons.auto_awesome_rounded, size: 14, color: l.color),
              Text(l.label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: l.color)),
              Text('${l.likes} beğeni / ${l.jobs} iş',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 9, color: UstanomiTokens.textMuted)),
            ]),
          ),
        ),
        if (l != PostGiftLevel.gold) const SizedBox(width: 6),
      ],
    ]);
  }
}

class _GiftChoice extends StatelessWidget {
  const _GiftChoice(
      {required this.gift,
      required this.unlocked,
      required this.selected,
      required this.onTap});
  final LiveGift gift;
  final bool unlocked;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PostGiftLevel need = unlockLevelOf(gift.tier);
    return Semantics(
      button: true,
      selected: selected,
      label: unlocked
          ? '${gift.title}, ${formatJeton(gift.coins)}'
          : '${gift.title}, ${need.label} seviyede açılır',
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('gift-${gift.code}'),
        onTap: unlocked ? onTap : null,
        child: Opacity(
          opacity: unlocked ? 1 : 0.45,
          child: Container(
            decoration: BoxDecoration(
              color: UstanomiTokens.bgElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: selected
                      ? UstanomiTokens.accentAmber
                      : UstanomiTokens.borderSubtle,
                  width: selected ? 2 : 1),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Stack(alignment: Alignment.center, children: <Widget>[
                    LiveGiftIcon(gift: gift, size: 48),
                    if (!unlocked)
                      const Icon(Icons.lock_rounded,
                          size: 18, color: Colors.white),
                  ]),
                  const SizedBox(height: 6),
                  Text(gift.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 12)),
                  Text(
                      unlocked
                          ? formatJeton(gift.coins)
                          : '${need.label} seviye',
                      style: TextStyle(
                          color: unlocked
                              ? UstanomiTokens.accentAmber
                              : need.color,
                          fontSize: 11)),
                ]),
          ),
        ),
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.text, this.action});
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
