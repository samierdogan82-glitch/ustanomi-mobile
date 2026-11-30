import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../auth/auth_controller.dart';
import '../auth/phone.dart';
import '../requests/lead_models.dart';
import '../requests/leads_repository.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../pro_onboarding/kyc_status_card.dart';
import '../pro_onboarding/payout_profile_screen.dart';
import '../social/own_posts.dart';
import '../social/social_controller.dart';
import '../social/social_repository.dart';
import '../social/video_grid.dart';
import '../settings/settings_screen.dart';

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
          data: (List<FeedVideo> v) => VideoGrid(
            videos: v,
            emptyText: 'Paylaştığın videolar burada görünür.',
            onOptions: (FeedVideo video) =>
                showOwnPostSheet(context, ref, video),
          ),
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

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          const Center(
            child: CircleAvatar(
              radius: 40,
              backgroundColor: UstanomiTokens.bgElevated,
              child:
                  Icon(Icons.person, size: 40, color: UstanomiTokens.textMuted),
            ),
          ),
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
            const SizedBox(height: 10),
            Center(
              child: OutlinedButton.icon(
                onPressed: () => context.push('/profile/edit'),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Profili düzenle'),
              ),
            ),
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
          ],
          if (auth.isLoggedIn)
            const _LeadStats()
          else ...<Widget>[
            const SizedBox(height: 16),
            Center(
              child: FilledButton(
                  onPressed: () => context.push('/login'),
                  child: const Text('Giriş yap')),
            ),
          ],
          const SizedBox(height: 24),
          if (auth.isLoggedIn) ...<Widget>[
            const _SectionTitle('PAYLAŞIMLARIM'),
            const _MyPosts(),
            const _SectionTitle('KAYDEDİLENLER'),
            const _SavedVideos(),
          ],
        ],
      ),
    );
  }
}

class _LeadStats extends ConsumerWidget {
  const _LeadStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Lead> leads = ref.watch(leadsProvider).value ?? const <Lead>[];
    final int open =
        leads.where((Lead l) => l.state == 'OPEN_FOR_OFFERS').length;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child:
          Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
        _Stat(value: leads.length, label: 'Talep'),
        const SizedBox(width: 40),
        _Stat(value: open, label: 'Teklif bekleyen'),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(children: <Widget>[
        Text('$value',
            style: UstanomiTokens.tabularMono.copyWith(fontSize: 22)),
        Text(label,
            style:
                const TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
      ]);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text,
            style: const TextStyle(
                color: UstanomiTokens.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8)),
      );
}
