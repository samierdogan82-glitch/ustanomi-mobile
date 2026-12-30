import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/areas.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../stories/stories_bar.dart';
import 'area_picker.dart';
import 'explore_screen.dart';

/// `/explore/stories` — UST-150 Ekran 030 (`Hikâyeler`):
/// Explore story bar + recent pro updates card + "Hikâyeyi aç" CTA.
class ExploreStoriesScreen extends ConsumerWidget {
  const ExploreStoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Hikâyeler'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Hikâyeler',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        SizedBox(height: 8),
                        Text(
                            'Keşfet hikâye çubuğundan ustaların gün içi paylaşımlarına ve izleyiciye geçilir.'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const StoriesBar(),
                            const SizedBox(height: 18),
                            Text(
                              'Takip ettiğin ustaların son işleri',
                              style: t.titleMedium?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Material(
                              color: c.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: c.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: <Widget>[
                                  _StoryRow(
                                    name: 'Emre Yılmaz',
                                    subtitle: 'Üç yeni paylaşım',
                                    showChevron: true,
                                    onTap: () => context.go('/feed'),
                                  ),
                                  Divider(height: 1, color: c.borderSubtle),
                                  _StoryRow(
                                    name: 'Ayşe Demir',
                                    subtitle: 'Bugünkü işler',
                                    onTap: () => context.go('/feed'),
                                  ),
                                  Divider(height: 1, color: c.borderSubtle),
                                  _StoryRow(
                                    name: 'Elif Kaya',
                                    subtitle: 'Çekimden kısa bir an',
                                    onTap: () => context.go('/feed'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton(
                            onPressed: () => context.go('/feed'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              backgroundColor: c.cta,
                              foregroundColor: c.onCta,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            child: const Text('Hikâyeyi aç'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 1,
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

class _StoryRow extends StatelessWidget {
  const _StoryRow({
    required this.name,
    required this.subtitle,
    required this.onTap,
    this.showChevron = false,
  });

  final String name;
  final String subtitle;
  final VoidCallback onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: c.bgElevated,
        child: Text(
          name.characters.first,
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      title: Text(name,
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: TextStyle(color: c.textMuted)),
      trailing: showChevron
          ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
          : null,
      onTap: onTap,
    );
  }
}

/// `/explore/nearby` — UST-150 Ekran 031 (`Yakında hizmet verenler`):
/// Approximate Konya service areas summary with sample district counts.
class NearbyProsScreen extends ConsumerWidget {
  const NearbyProsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final Area area = ref.watch(exploreSearchProvider).area;
    final String cityLabel = area.city ?? 'Konya';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Yakında hizmet verenler'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Yakında hizmet verenler',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        SizedBox(height: 8),
                        Text(
                            'Yaklaşık hizmet bölgeleri gösterilir. Bu sayılar örnek veridir.'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: _MetricTile(
                                    label: 'Selçuklu',
                                    value: '4',
                                    bg: const Color(0xFFEFEAE1),
                                    fg: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _MetricTile(
                                    label: 'Karatay',
                                    value: '3',
                                    bg: const Color(0xFFE5F3EA),
                                    fg: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _MetricTile(
                                    label: 'Toplam',
                                    value: '7',
                                    bg: const Color(0xFFE5EFFA),
                                    fg: c.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            Text(
                              '$cityLabel’da seçili bölgeler',
                              style: t.titleMedium?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Material(
                              color: c.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: c.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: <Widget>[
                                  ListTile(
                                    leading: Icon(Icons.place_outlined,
                                        color: c.amberText),
                                    title: const Text('Selçuklu',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    subtitle: const Text('4 uygun uzman'),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () {
                                      ref
                                          .read(exploreSearchProvider.notifier)
                                          .setArea(const Area(
                                              city: 'Konya',
                                              district: 'Selçuklu'));
                                      context.go('/explore');
                                    },
                                  ),
                                  Divider(height: 1, color: c.borderSubtle),
                                  ListTile(
                                    leading: Icon(Icons.place_outlined,
                                        color: c.amberText),
                                    title: const Text('Karatay',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    subtitle: const Text('3 uygun uzman'),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () {
                                      ref
                                          .read(exploreSearchProvider.notifier)
                                          .setArea(const Area(
                                              city: 'Konya',
                                              district: 'Karatay'));
                                      context.go('/explore');
                                    },
                                  ),
                                  Divider(height: 1, color: c.borderSubtle),
                                  ListTile(
                                    leading: Icon(Icons.edit_outlined,
                                        color: c.amberText),
                                    title: const Text('Bölgeyi değiştir',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () async {
                                      final Area? picked = await showAreaPicker(
                                          context,
                                          initial: area);
                                      if (picked != null && context.mounted) {
                                        ref
                                            .read(
                                                exploreSearchProvider.notifier)
                                            .setArea(picked);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton(
                            onPressed: () => context.go('/explore'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              backgroundColor: c.cta,
                              foregroundColor: c.onCta,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            child: const Text('Listeye dön'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 1,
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  final String label;
  final String value;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: fg.withAlpha(180))),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: fg)),
        ],
      ),
    );
  }
}
