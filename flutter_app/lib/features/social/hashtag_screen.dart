import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/feed_repository.dart';
import 'linked_text.dart';
import 'video_grid.dart';

/// First page of videos carrying #tag (talent_feed.php ?tag=).
final hashtagFeedProvider = FutureProvider.autoDispose.family<FeedPage, String>(
    (Ref ref, String tag) =>
        ref.watch(feedRepositoryProvider).fetchPage(tag: tag));

/// `/tag/:tag` — the videos of one hashtag, as a grid.
class HashtagScreen extends ConsumerWidget {
  HashtagScreen({super.key, required String tag})
      : tag = normalizeHashtag(tag.replaceFirst('#', ''));
  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<FeedPage> page = ref.watch(hashtagFeedProvider(tag));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        leading: backOrHome(context),
        title: Text('#$tag'),
      ),
      body: page.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(e is ApiException ? e.message : 'Videolar yüklenemedi.',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
              onPressed: () => ref.invalidate(hashtagFeedProvider(tag)),
              child: const Text('Tekrar dene'),
            ),
          ]),
        ),
        data: (FeedPage p) => ListView(children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(children: <Widget>[
              const CircleAvatar(
                radius: 28,
                backgroundColor: UstanomiTokens.bgElevated,
                child: Text('#',
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: UstanomiTokens.accentAmber)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('#$tag',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                    Text(
                      p.hasMore
                          ? '${p.items.length}+ video'
                          : '${p.items.length} video',
                      style: const TextStyle(color: UstanomiTokens.textMuted),
                    ),
                  ],
                ),
              ),
            ]),
          ),
          VideoGrid(
              videos: p.items,
              emptyText: 'Bu etiketle henüz video paylaşılmadı.'),
        ]),
      ),
    );
  }
}
