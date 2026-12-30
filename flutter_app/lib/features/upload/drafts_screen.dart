import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../feed/poster_image.dart';
import '../social/social_models.dart' show relativeTimeTr;
import 'clip_edit_screen.dart' show formatClipTime;
import 'drafts.dart';

const String kDraftsPath = '/drafts';

/// "Taslaklar (2)" entry on the own profile; hidden while there are none.
class DraftsEntry extends ConsumerWidget {
  const DraftsEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int n = ref.watch(draftsProvider).value?.length ?? 0;
    if (n == 0) return const SizedBox.shrink();
    return ListTile(
      leading:
          const Icon(Icons.drafts_outlined, color: UstanomiTokens.accentAmber),
      title: Text('Taslaklar ($n)'),
      subtitle: const Text('Yalnız sen görürsün'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(kDraftsPath),
    );
  }
}

/// Unpublished videos on this device; tap to continue, ⋯ to delete.
class DraftsScreen extends ConsumerWidget {
  const DraftsScreen({super.key});

  Future<void> _delete(
      BuildContext context, WidgetRef ref, VideoDraft d) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Taslak silinsin mi?'),
        content: const Text('Video bu cihazdan silinir, geri alınamaz.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: UstanomiTokens.accentCoral),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(draftsProvider.notifier).delete(d.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => DarkSurface(
      child: Builder(builder: (BuildContext context) => _dark(context, ref)));

  Widget _dark(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<VideoDraft>> drafts = ref.watch(draftsProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Taslaklar'),
      ),
      body: drafts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, _) => const Center(
            child: Text('Taslaklar okunamadı.',
                style: TextStyle(color: UstanomiTokens.textMuted))),
        data: (List<VideoDraft> list) => list.isEmpty
            ? const Center(
                child: Text('Taslak yok.',
                    style: TextStyle(color: UstanomiTokens.textMuted)))
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (BuildContext context, int i) {
                  final VideoDraft d = list[i];
                  final Duration len = d.edit?.length ?? d.duration;
                  return ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        width: 40,
                        height: 64,
                        child: PosterImage(
                            url: d.posterPath,
                            fallback: const ColoredBox(
                                color: UstanomiTokens.bgElevated,
                                child: Icon(Icons.movie_outlined, size: 18))),
                      ),
                    ),
                    title: Text(d.title.isEmpty ? 'Başlıksız' : d.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                        '${len > Duration.zero ? '${formatClipTime(len)} · ' : ''}'
                        '${_ago(d.savedAt)}'),
                    onTap: () => context.push('/upload', extra: d),
                    trailing: IconButton(
                      tooltip: 'Taslağı sil',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(context, ref, d),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// "3 sa önce"; "şimdi" stays as is.
String _ago(DateTime t) {
  final String r = relativeTimeTr(t);
  return r == 'şimdi' ? r : '$r önce';
}
