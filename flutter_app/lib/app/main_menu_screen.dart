import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/messages/inbox_screen.dart' show kInboxPath;
import 'brand_mark.dart';
import 'create_sheet.dart';
import 'floating_nav.dart';
import 'nav.dart';
import 'router.dart';
import 'theme.dart';

/// UST-150 Ekran 007 — Ana menü ("Bugün hangi işi halletmek istersin?").
class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Ana menü'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              showDragHandle: true,
              builder: (_) => const SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Ustanomi Ana Menü',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                      SizedBox(height: 8),
                      Text(
                          'Akış, keşif, talep oluşturma, gelen kutusu ve profil '
                          'ekranlarına tek yerden geçiş yapabilirsin.'),
                    ],
                  ),
                ),
              ),
            ),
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
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1710),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                UstanomiMark(size: 16),
                                SizedBox(width: 8),
                                Text(
                                  'USTANOMI',
                                  style: TextStyle(
                                    color: Color(0xFFFAF7F2),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Bugün hangi işi halletmek istersin?',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(color: c.textPrimary),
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
                              _MenuRow(
                                icon: Icons.home_outlined,
                                title: 'Ana Sayfa',
                                subtitle: 'İş örneklerini izle',
                                onTap: () => context.go('/feed'),
                              ),
                              Divider(height: 1, color: c.borderSubtle),
                              _MenuRow(
                                icon: Icons.search,
                                title: 'Keşfet',
                                subtitle: 'Usta, kategori ve hızlı erişim',
                                onTap: () => context.go('/explore'),
                              ),
                              Divider(height: 1, color: c.borderSubtle),
                              _MenuRow(
                                icon: Icons.add,
                                title: 'Oluştur',
                                subtitle: 'Paylaşım yap veya talep aç',
                                onTap: () => showCreateSheet(context),
                              ),
                              Divider(height: 1, color: c.borderSubtle),
                              _MenuRow(
                                icon: Icons.chat_bubble_outline_rounded,
                                title: 'Gelen kutusu',
                                subtitle: 'Mesaj, teklif ve iş takibi',
                                onTap: () => context.go(kInboxPath),
                              ),
                              Divider(height: 1, color: c.borderSubtle),
                              _MenuRow(
                                icon: Icons.person_outline,
                                title: 'Profil',
                                subtitle: 'Hesap ve usta araçları',
                                onTap: () => context.go('/profile'),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(height: 16),
                        FilledButton(
                          key: const Key('main-menu-feed-cta'),
                          onPressed: () => context.go('/feed'),
                          child: const Text('Akışa git'),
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
        onSelect: (int idx) {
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
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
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
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: c.amberText),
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
