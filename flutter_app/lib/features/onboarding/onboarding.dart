import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand_mark.dart';
import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/session/session_store.dart';
import '../auth/auth_controller.dart' show kSavedAccountKey;
import '../messages/inbox_screen.dart' show kInboxPath;

/// First-launch welcome screen (UST-150 Ekran 001: "İşini ehline bırak").

const String kOnboardingPath = '/onboarding';
const String kOnboardingSeenKey = 'onboarding.seen';
const String kSelectedAreaKey = 'onboarding.area';
const String _kPilotCity = 'Konya';
const List<String> _kPilotDistricts = <String>[
  'Selçuklu',
  'Meram',
  'Karatay',
];

/// Off in tests that start the whole app and expect the feed.
final Provider<bool> onboardingEnabledProvider =
    Provider<bool>((Ref ref) => true);

/// True while the welcome screen still has to be shown.
class OnboardingController extends Notifier<bool> {
  @override
  bool build() => false;

  /// Startup: decide from the device store. Someone who already has a saved
  /// account used the app before this screen existed and is not shown it.
  Future<void> load() async {
    if (!ref.read(onboardingEnabledProvider)) return;
    final SessionStore store = ref.read(sessionStoreProvider);
    final bool seen = await store.read(kOnboardingSeenKey) != null ||
        await store.read(kSavedAccountKey) != null;
    state = !seen;
  }

  /// "Üye olmadan keşfet" or "Telefonla devam et": never shown again on this install.
  Future<void> complete() async {
    state = false;
    await ref.read(sessionStoreProvider).write(kOnboardingSeenKey, '1');
  }
}

final NotifierProvider<OnboardingController, bool> onboardingProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);

/// Router rule: everything leads to welcome while pending, and welcome is
/// unreachable afterwards.
String? onboardingRedirect(bool pending, String location) {
  if (pending) return location == kOnboardingPath ? null : kOnboardingPath;
  return location == kOnboardingPath ? '/feed' : null;
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final String _selectedCity = _kPilotCity;
  String _selectedDistrict = _kPilotDistricts.first;

  Future<void> _goFeed() async {
    await ref.read(onboardingProvider.notifier).complete();
    if (mounted) context.go('/feed');
  }

  Future<void> _goLogin() async {
    await ref.read(onboardingProvider.notifier).complete();
    if (mounted) context.go('/login');
  }

  Future<void> _pickArea() async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Pilot bölgesi seç',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'İlk sürümde $_kPilotCity merkez ilçelerinde hizmet veriliyor.',
                style: Theme.of(sheet)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: sheet.colors.textMuted),
              ),
              const SizedBox(height: 12),
              for (final String d in _kPilotDistricts)
                ListTile(
                  leading: Icon(
                    Icons.pin_drop_outlined,
                    color: d == _selectedDistrict
                        ? sheet.colors.amberText
                        : sheet.colors.textMuted,
                  ),
                  title: Text('$_kPilotCity, $d'),
                  trailing: d == _selectedDistrict
                      ? Icon(Icons.check, color: sheet.colors.amberText)
                      : null,
                  onTap: () => Navigator.of(sheet).pop(d),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDistrict = picked);
      await ref
          .read(sessionStoreProvider)
          .write(kSelectedAreaKey, '$_selectedCity, $picked');
    }
  }

  void _showInfo() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const UstanomiWordmark(height: 24),
              const SizedBox(height: 12),
              Text(
                'İlk açılışta kayıt ve misafir deneyimi birbirinden ayrılır. '
                'Ödemen iş onaylanana kadar PayTR güvenli havuzunda bekler.',
                style: Theme.of(sheet)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: sheet.colors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: IconButton(
          key: const Key('onboarding-back'),
          tooltip: 'Atla',
          icon: const Icon(Icons.chevron_left_rounded, size: 28),
          onPressed: _goFeed,
        ),
        title: const Text('İşini ehline bırak'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: _showInfo,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: CustomScrollView(
              slivers: <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  sliver: SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: AspectRatio(
                            aspectRatio: 547 / 370,
                            child: Image.asset(
                              'assets/brand/ustanomi_hero_marangoz.png',
                              fit: BoxFit.cover,
                              semanticLabel: 'Ustanomi marangoz iş başında',
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Yakınındaki ustaların yaptığı işleri gör. Fiyat iste, teklifleri karşılaştır.',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    color: c.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                        ),
                        const SizedBox(height: 16),
                        Material(
                          color: c.bgSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(color: c.borderSubtle),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: <Widget>[
                              _ActionRow(
                                key: const Key('onboarding-area'),
                                icon: Icons.pin_drop_outlined,
                                title: '$_selectedCity, $_selectedDistrict',
                                subtitle: 'Bölgeyi değiştir',
                                onTap: _pickArea,
                              ),
                              Divider(height: 1, color: c.borderSubtle),
                              _ActionRow(
                                key: const Key('onboarding-skip'),
                                icon: Icons.person_outline,
                                title: 'Üye olmadan keşfet',
                                subtitle: 'Önce işlere göz at',
                                onTap: _goFeed,
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(height: 16),
                        FilledButton(
                          key: const Key('onboarding-next'),
                          onPressed: _goLogin,
                          child: const Text('Telefonla devam et'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 0,
        onSelect: (int idx) async {
          await ref.read(onboardingProvider.notifier).complete();
          if (!context.mounted) return;
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () async {
          await ref.read(onboardingProvider.notifier).complete();
          if (context.mounted) await showCreateSheet(context);
        },
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: c.textMuted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
