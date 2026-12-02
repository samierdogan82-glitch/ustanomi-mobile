import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ustanomi_domain.dart';
import '../jobs/job_models.dart';
import '../jobs/jobs_repository.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../auth/phone.dart';
import '../requests/lead_models.dart';
import '../requests/leads_repository.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../pro_onboarding/kyc_status_card.dart';
import '../pro_onboarding/payout_profile_screen.dart';
import '../social/follow_list_screen.dart';
import '../upload/drafts_screen.dart';
import '../social/own_posts.dart';
import '../social/pro_details_edit_screen.dart';
import '../social/social_controller.dart';
import '../social/social_repository.dart';
import '../social/video_grid.dart';
import '../settings/settings_screen.dart';
import '../stories/highlights.dart';
import 'avatar_repository.dart';

/// The signed-in user's saved videos; refetches when the saved set changes.
final FutureProvider<List<FeedVideo>> savedVideosProvider =
    FutureProvider<List<FeedVideo>>((Ref ref) async {
  ref.watch(savedPostsProvider);
  final Map<String, FeedVideo?> overrides = ref.watch(postOverridesProvider);
  return PostOverrides.apply(
      overrides, await ref.watch(socialRepositoryProvider).saved());
});

/// "Paylaşımlarım": the user's own videos with edit / delete on each tile.
class _MyPosts extends ConsumerWidget {
  const _MyPosts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(myPostsProvider).when(
          loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())),
          error: (Object e, _) => const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Paylaşımlar yüklenemedi.',
                  style: TextStyle(color: UstanomiTokens.textMuted))),
          data: (List<FeedVideo> v) => Column(children: <Widget>[
            // Unpublished videos on this device, above the posts (TikTok).
            const DraftsEntry(),
            VideoGrid(
              videos: v,
              emptyText: 'Paylaştığın videolar burada görünür.',
              onOptions: (FeedVideo video) =>
                  showOwnPostSheet(context, ref, video),
            ),
          ]),
        );
  }
}

class _SavedVideos extends ConsumerWidget {
  const _SavedVideos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(savedVideosProvider).when(
          loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())),
          error: (Object e, _) => const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Kaydedilenler yüklenemedi.',
                  style: TextStyle(color: UstanomiTokens.textMuted))),
          data: (List<FeedVideo> v) => VideoGrid(
              videos: v, emptyText: 'Kaydettiğin videolar burada görünür.'),
        );
  }
}

/// The signed-in user's liked videos ("Beğenilenler", private).
final FutureProvider<List<FeedVideo>> likedVideosProvider =
    FutureProvider<List<FeedVideo>>((Ref ref) async {
  ref.watch(likedPostsProvider);
  final Map<String, FeedVideo?> overrides = ref.watch(postOverridesProvider);
  return PostOverrides.apply(
      overrides, await ref.watch(socialRepositoryProvider).liked());
});

const String kTabPosts = 'Paylaşımlar';
const String kTabSaved = 'Kaydedilenler';
const String kTabLiked = 'Beğenilenler';

class _LikedVideos extends ConsumerWidget {
  const _LikedVideos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(likedVideosProvider).when(
          loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator())),
          error: (Object e, _) => const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Beğenilenler yüklenemedi.',
                  style: TextStyle(color: UstanomiTokens.textMuted))),
          data: (List<FeedVideo> v) => VideoGrid(
              videos: v,
              emptyText: 'Beğendiğin videoları yalnızca sen görürsün.'),
        );
  }
}

/// TikTok-style tabs under the header: own posts, saved, liked.
class _ProfileTabs extends StatefulWidget {
  const _ProfileTabs();

  @override
  State<_ProfileTabs> createState() => _ProfileTabsState();
}

class _ProfileTabsState extends State<_ProfileTabs> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Column(children: <Widget>[
      DefaultTabController(
        length: 3,
        child: TabBar(
          onTap: (int i) => setState(() => _tab = i),
          indicatorColor: UstanomiTokens.accentAmber,
          tabs: const <Widget>[
            Tab(icon: Icon(Icons.grid_on, size: 20), text: kTabPosts),
            Tab(icon: Icon(Icons.bookmark_border, size: 20), text: kTabSaved),
            Tab(icon: Icon(Icons.favorite_border, size: 20), text: kTabLiked),
          ],
        ),
      ),
      switch (_tab) {
        0 => const _MyPosts(),
        1 => const _SavedVideos(),
        _ => const _LikedVideos(),
      },
    ]);
  }
}

/// Followers / following / likes, TikTok order.
class _CountsRow extends StatelessWidget {
  const _CountsRow({required this.user});
  final AuthUser user;

  @override
  Widget build(BuildContext context) {
    Widget cell(int n, String label, [FollowListKind? list]) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
            onTap: list == null
                ? null
                : () => context.push(list == FollowListKind.followers
                    ? '$kFollowListPath?tab=followers'
                    : kFollowListPath),
            child: Column(children: <Widget>[
              Text(formatCompactCount(n),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              Text(label,
                  style: const TextStyle(
                      color: UstanomiTokens.textMuted, fontSize: 12)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
      child: Row(children: <Widget>[
        cell(user.followingCount, 'Takip', FollowListKind.following),
        cell(user.followersCount, 'Takipçi', FollowListKind.followers),
        cell(user.likesCount, 'Beğeni'),
      ]),
    );
  }
}

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    // Counts change elsewhere (follows, likes); fetch them on every visit.
    Future<void>.microtask(
        () => ref.read(authControllerProvider.notifier).refreshUser());
  }

  void _share(AuthUser user) => SharePlus.instance.share(
      ShareParams(text: '${user.displayName} (${user.handle}) Ustanomi\'de'));

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);

    return Scaffold(
      appBar: AppBar(
          title: const Text('Profil'),
          backgroundColor: UstanomiTokens.bgPrimary,
          actions: <Widget>[
            IconButton(
              tooltip: kSettingsTitle,
              icon: const Icon(Icons.menu),
              onPressed: () => context.push(kSettingsPath),
            ),
          ]),
      body: ListView(
        children: <Widget>[
          const SizedBox(height: 24),
          Center(child: UserAvatar(url: auth.user?.avatarUrl)),
          const SizedBox(height: 12),
          Center(
            child: Text(
              auth.isLoggedIn
                  ? (auth.user != null && auth.user!.displayName.isNotEmpty
                      ? auth.user!.displayName
                      : maskTrMobile(auth.phone ?? ''))
                  : 'Misafir',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (auth.isLoggedIn && auth.user != null) ...<Widget>[
            if (<String>[
              if ((auth.user!.handle ?? '').isNotEmpty) auth.user!.handle!,
              if (auth.user!.professionTitle.isNotEmpty)
                auth.user!.professionTitle,
              if (auth.user!.city.isNotEmpty) auth.user!.city,
            ].isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Center(
                  child: Text(
                    <String>[
                      if ((auth.user!.handle ?? '').isNotEmpty)
                        auth.user!.handle!,
                      if (auth.user!.professionTitle.isNotEmpty)
                        auth.user!.professionTitle,
                      if (auth.user!.city.isNotEmpty) auth.user!.city,
                    ].join(' · '),
                    style: const TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 13),
                  ),
                ),
              ),
            _CountsRow(user: auth.user!),
            if ((auth.user!.bio ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 10),
                child: Text(auth.user!.bio!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(height: 1.35)),
              ),
            // Equal-width buttons (TikTok): two side by side fit narrow phones.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => context.push('/profile/edit'),
                    child: const Text('Profili düzenle',
                        overflow: TextOverflow.ellipsis),
                  ),
                ),
                if ((auth.user!.handle ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _share(auth.user!),
                      child: const Text('Profili paylaş',
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ]),
            ),
            // What is waiting for this account: requests and jobs for a
            // customer; open leads, jobs and earnings for a pro.
            _AccountPanel(user: auth.user!),
            // Customers are invited to apply; pros see their KYC state.
            if (!auth.user!.isPro)
              BecomeProCard(onApply: () => context.push('/become-pro'))
            else
              KycStatusCard(
                  user: auth.user!,
                  onReapply: auth.user!.canApplyForPro
                      ? () => context.push('/become-pro')
                      : null),
            // Pros: IBAN / unvan / TCKN-VKN, required before the first offer.
            if (auth.user!.isPro)
              PayoutProfileTile(
                  onOpen: () => context.push(kPayoutProfilePathRoute)),
            // Pros publish stories, so they keep highlights on the profile.
            if (auth.user!.isPro)
              HighlightsRow(userId: auth.user!.id, isMe: true),
            // Pros with a public profile: working hours and price list.
            if (auth.user!.isPro && (auth.user!.handle ?? '').isNotEmpty)
              ProDetailsTile(onOpen: () => context.push(kProDetailsPath)),
          ],
          if (!auth.isLoggedIn) ...<Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(32, 12, 32, 0),
              child: Text(
                  'Talep oluşturmak, teklifleri karşılaştırmak ve ödemeni güvenli havuzda tutmak için giriş yap.',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: UstanomiTokens.textMuted, height: 1.45)),
            ),
            const SizedBox(height: 16),
            Center(
              child: FilledButton(
                  onPressed: () => context.push('/login'),
                  child: const Text('Giriş yap')),
            ),
          ],
          const SizedBox(height: 16),
          if (auth.isLoggedIn) const _ProfileTabs(),
        ],
      ),
    );
  }
}

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

/// Money still in the pool for a job in one of these states.
const Set<String> _kActiveJobStates = <String>{
  'FUNDS_HELD_IN_POOL',
  'WORK_IN_PROGRESS',
  'DISPUTED',
};

/// The account's own business at a glance, with one tap to each list.
class _AccountPanel extends ConsumerWidget {
  const _AccountPanel({required this.user});
  final AuthUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<EscrowJob> jobs =
        ref.watch(jobsProvider).value ?? const <EscrowJob>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: user.isPro
          ? _ProPanel(user: user, jobs: jobs)
          : _CustomerPanel(jobs: jobs),
    );
  }
}

class _CustomerPanel extends ConsumerWidget {
  const _CustomerPanel({required this.jobs});
  final List<EscrowJob> jobs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Lead> leads = ref.watch(leadsProvider).value ?? const <Lead>[];
    final List<Lead> open = leads.where((Lead l) => l.isOpen).toList();
    final int offers =
        open.fold<int>(0, (int sum, Lead l) => sum + l.offersCount);
    final List<EscrowJob> active = jobs
        .where((EscrowJob j) => _kActiveJobStates.contains(j.escrowStatus))
        .toList();
    final int held =
        active.fold<int>(0, (int sum, EscrowJob j) => sum + j.amountKurus);
    return Column(children: <Widget>[
      IntrinsicHeight(
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ShortcutTile(
                  key: const Key('profile-requests'),
                  icon: Icons.assignment_outlined,
                  title: 'Taleplerim',
                  subtitle: leads.isEmpty
                      ? 'Henüz talep yok'
                      : '${open.length} açık${offers > 0 ? ' · $offers teklif' : ''}',
                  badge: offers,
                  onTap: () => context.push('/requests'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ShortcutTile(
                  key: const Key('profile-jobs'),
                  icon: Icons.verified_user_outlined,
                  color: UstanomiTokens.accentSecondary,
                  title: 'İşlerim',
                  subtitle: active.isEmpty
                      ? 'Aktif iş yok'
                      : '${active.length} aktif · ${_tl(held)} havuzda',
                  onTap: () => context.push('/jobs'),
                ),
              ),
            ]),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => context.push('/requests/new'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Yeni talep oluştur'),
        ),
      ),
    ]);
  }
}

class _ProPanel extends ConsumerWidget {
  const _ProPanel({required this.user, required this.jobs});
  final AuthUser user;
  final List<EscrowJob> jobs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A pro also sees jobs they ordered as a customer; earnings count only
    // the ones they do.
    final List<EscrowJob> mine =
        jobs.where((EscrowJob j) => j.masterId == user.id).toList();
    int net(Iterable<EscrowJob> list) => list.fold<int>(
        0,
        (int sum, EscrowJob j) =>
            sum +
            UstanomiDomain.calculateEscrowSplitKurus(j.amountKurus)
                .proPayoutKurus);
    final List<EscrowJob> active = mine
        .where((EscrowJob j) => _kActiveJobStates.contains(j.escrowStatus))
        .toList();
    final int pending = net(active);
    final int released = net(mine.where(
        (EscrowJob j) => j.escrowStatus == 'CUSTOMER_APPROVED_RELEASED'));
    // Open leads need a verified account (api/leads.php answers 403
    // otherwise), so the count is only asked for when it can be given.
    final int? openLeads = user.isVerifiedMaster
        ? ref.watch(proLeadsProvider).value?.where((Lead l) => l.isOpen).length
        : null;
    return Column(children: <Widget>[
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: UstanomiTokens.nightGradient,
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
          border: Border.all(color: UstanomiTokens.borderSubtle),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('Kazancım',
                  style: TextStyle(
                      color: UstanomiTokens.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Row(children: <Widget>[
                Expanded(
                  child: _Money(
                      key: const Key('earn-pending'),
                      label: 'Havuzda bekleyen',
                      value: _tl(pending),
                      icon: Icons.lock_outline_rounded,
                      color: UstanomiTokens.info),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Money(
                      key: const Key('earn-released'),
                      label: 'Onaylanan hak ediş',
                      value: _tl(released),
                      icon: Icons.check_circle_outline_rounded,
                      color: UstanomiTokens.accentSecondary),
                ),
              ]),
              const SizedBox(height: 10),
              const Text(
                  'Net tutarlar (hizmet bedeli düşülmüş), son işlerinden. Onaylananlar banka transferiyle ödenir.',
                  style: TextStyle(
                      color: UstanomiTokens.textMuted,
                      fontSize: 12,
                      height: 1.4)),
            ]),
      ),
      const SizedBox(height: 12),
      IntrinsicHeight(
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ShortcutTile(
                  key: const Key('profile-leads'),
                  icon: Icons.inbox_outlined,
                  title: 'Açık talepler',
                  subtitle: openLeads == null
                      ? (user.isVerifiedMaster
                          ? 'Teklif ver'
                          : 'Doğrulama sonrası açılır')
                      : (openLeads == 0
                          ? 'Şu an talep yok'
                          : '$openLeads talep teklif bekliyor'),
                  onTap: () => context.push('/requests'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ShortcutTile(
                  key: const Key('profile-jobs'),
                  icon: Icons.handyman_outlined,
                  color: UstanomiTokens.accentSecondary,
                  title: 'İşlerim',
                  subtitle: active.isEmpty
                      ? 'Aktif iş yok'
                      : '${active.length} aktif iş',
                  onTap: () => context.push('/jobs'),
                ),
              ),
            ]),
      ),
    ]);
  }
}

class _Money extends StatelessWidget {
  const _Money({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: UstanomiTokens.textMuted, fontSize: 12)),
          ),
        ]),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              style: UstanomiTokens.tabularMono.copyWith(fontSize: 20)),
        ),
      ]);
}
