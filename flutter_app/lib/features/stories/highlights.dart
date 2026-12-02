import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import 'stories_models.dart';
import 'stories_repository.dart';
import 'story_upload_screen.dart' show newStoryRequestId;
import 'story_viewer_screen.dart';

const String kHighlightNewPath = '/profile/highlights/new';
String highlightEditPath(int id) => '/profile/highlights/$id';
const int kHighlightTitleMax = 30;

/// Signed-in user id; every highlight cache below is keyed on it, so a
/// switch of account drops the previous account's collections and covers.
int? _me(Ref ref) =>
    ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

/// [userId]'s highlights I may see (server filters per item).
final highlightsProvider = FutureProvider.autoDispose
    .family<List<StoryHighlight>, int>((Ref ref, int userId) {
  _me(ref);
  return ref.watch(storiesRepositoryProvider).highlights(userId);
});

/// My own stories, expired ones included.
final storyArchiveProvider =
    FutureProvider.autoDispose<List<ArchivedStory>>((Ref ref) {
  _me(ref);
  return ref.watch(storiesRepositoryProvider).archive();
});

/// Close-friends files need the session cookie; public ones nothing.
Map<String, String> storyMediaHeaders(WidgetRef ref, bool closeFriends) {
  if (!closeFriends) return const <String, String>{};
  final Map<String, String> c = ref.read(apiClientProvider).sessionCookies;
  if (c.isEmpty) return const <String, String>{};
  return <String, String>{
    'Cookie': c.entries
        .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
        .join('; '),
  };
}

/// A round cover; video or missing covers get a visible fallback icon.
class _Cover extends ConsumerWidget {
  const _Cover(
      {required this.url,
      required this.isVideo,
      required this.closeFriends,
      this.size = 64});
  final String? url;
  final bool isVideo;
  final bool closeFriends;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget fallback = ColoredBox(
      color: UstanomiTokens.bgElevated,
      child: Icon(isVideo ? Icons.videocam_outlined : Icons.auto_stories,
          color: UstanomiTokens.textMuted, size: size * 0.4),
    );
    final String? u = url;
    final bool remote = u != null && u.startsWith('http');
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: (!remote || isVideo)
            ? fallback
            : Image.network(u,
                fit: BoxFit.cover,
                headers: storyMediaHeaders(ref, closeFriends),
                errorBuilder: (_, __, ___) => fallback),
      ),
    );
  }
}

/// Plays a highlight in the story viewer (only the items I may see).
Future<void> openHighlight(
    BuildContext context, WidgetRef ref, StoryHighlight h) async {
  try {
    final ({String title, StoryGroup group}) r =
        await ref.read(storiesRepositoryProvider).highlight(h.id);
    if (!context.mounted) return;
    await openStoryViewer(context, <StoryGroup>[r.group], 0, title: r.title);
  } on ApiException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// Profile row of highlight circles. Others: hidden while empty or on
/// error. Owner: a "Yeni" circle, long-press to edit, error with retry.
class HighlightsRow extends ConsumerWidget {
  const HighlightsRow({super.key, required this.userId, required this.isMe});
  final int userId;
  final bool isMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StoryHighlight>> hl =
        ref.watch(highlightsProvider(userId));
    if (hl.hasError && !hl.isLoading) {
      if (!isMe) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: <Widget>[
          const Expanded(
            child: Text('Öne çıkanlar yüklenemedi.',
                style: TextStyle(color: UstanomiTokens.textMuted)),
          ),
          TextButton(
              onPressed: () => ref.invalidate(highlightsProvider(userId)),
              child: const Text('Tekrar dene')),
        ]),
      );
    }
    final List<StoryHighlight>? list = hl.value;
    if (list == null) {
      return const SizedBox(
          height: 104,
          child: Center(
              child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))));
    }
    if (list.isEmpty && !isMe) return const SizedBox.shrink();
    return SizedBox(
      height: 104,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: <Widget>[
          if (isMe)
            _Bubble(
              label: 'Yeni',
              semantics: 'Yeni öne çıkan oluştur',
              onTap: () => context.push(kHighlightNewPath),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: UstanomiTokens.textMuted),
                ),
                child: const Icon(Icons.add),
              ),
            ),
          for (final StoryHighlight h in list)
            _Bubble(
              label: h.title,
              semantics: 'Öne çıkan: ${h.title}',
              onTap: h.count == 0
                  ? (isMe ? () => context.push(highlightEditPath(h.id)) : null)
                  : () => openHighlight(context, ref, h),
              onLongPress:
                  isMe ? () => context.push(highlightEditPath(h.id)) : null,
              child: _Cover(
                  url: h.coverUrl,
                  isVideo: h.coverIsVideo,
                  closeFriends: h.coverCloseFriends),
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.label,
    required this.semantics,
    required this.child,
    this.onTap,
    this.onLongPress,
  });
  final String label;
  final String semantics;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: semantics,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 76,
            child: Column(children: <Widget>[
              child,
              const SizedBox(height: 4),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      );
}

/// Asks for a title (new highlight). Null when cancelled.
Future<String?> askHighlightTitle(BuildContext context,
        {String initial = ''}) =>
    showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _TitleDialog(initial: initial),
    );

class _TitleDialog extends StatefulWidget {
  const _TitleDialog({required this.initial});
  final String initial;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final TextEditingController _c =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Öne çıkan adı'),
        content: TextField(
          controller: _c,
          autofocus: true,
          maxLength: kHighlightTitleMax,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Örn. Banyo işleri'),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: _c.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_c.text.trim()),
              child: const Text('Tamam')),
        ],
      );
}

/// Viewer action on my own story: add it to an existing highlight or a
/// new one. Returns a message to show, or throws [ApiException].
Future<void> showAddToHighlightSheet(
    BuildContext context, WidgetRef ref, int storyId) async {
  final int? me = ref.read(authControllerProvider).user?.id;
  final StoriesRepository repo = ref.read(storiesRepositoryProvider);
  final Future<List<StoryHighlight>> load = me == null
      ? Future<List<StoryHighlight>>.value(const <StoryHighlight>[])
      : repo.highlights(me);
  final Object? choice = await showModalBottomSheet<Object>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext sheet) => SafeArea(
      child: FutureBuilder<List<StoryHighlight>>(
        future: load,
        builder: (BuildContext context, AsyncSnapshot<List<StoryHighlight>> a) {
          if (a.hasError) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                  a.error is ApiException
                      ? (a.error! as ApiException).message
                      : 'Öne çıkanlar yüklenemedi.',
                  textAlign: TextAlign.center),
            );
          }
          if (!a.hasData) {
            return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()));
          }
          return ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6),
            child: ListView(shrinkWrap: true, children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Öne Çıkanlar\'a ekle',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: const Text('Yeni öne çıkan'),
                onTap: () => Navigator.of(sheet).pop('new'),
              ),
              for (final StoryHighlight h in a.data!)
                ListTile(
                  leading: _Cover(
                      url: h.coverUrl,
                      isVideo: h.coverIsVideo,
                      closeFriends: h.coverCloseFriends,
                      size: 40),
                  title: Text(h.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${h.count} hikâye'),
                  onTap: () => Navigator.of(sheet).pop(h),
                ),
            ]),
          );
        },
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  String? done;
  try {
    if (choice == 'new') {
      final String? title = await askHighlightTitle(context);
      if (title == null) return;
      await repo.createHighlight(title, <int>[storyId],
          requestId: newStoryRequestId());
      done = '"$title" öne çıkanı oluşturuldu.';
    } else if (choice is StoryHighlight) {
      await repo.editHighlightItems(choice.id, add: <int>[storyId]);
      done = '"${choice.title}" öne çıkanına eklendi.';
    }
    if (me != null) ref.invalidate(highlightsProvider(me));
  } on ApiException catch (e) {
    done = e.message;
  }
  if (done != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
  }
}

/// Create (id null) or edit one of my highlights: title, stories from the
/// archive (expired ones too), cover, delete.
class HighlightEditorScreen extends ConsumerStatefulWidget {
  const HighlightEditorScreen({super.key, this.highlightId});
  final int? highlightId;

  @override
  ConsumerState<HighlightEditorScreen> createState() =>
      _HighlightEditorScreenState();
}

class _HighlightEditorScreenState extends ConsumerState<HighlightEditorScreen> {
  final TextEditingController _title = TextEditingController();
  final List<int> _selected = <int>[];
  int? _cover;

  /// What the server has, for an edit (to send only the difference).
  String _origTitle = '';
  Set<int> _origItems = <int>{};
  int? _origCover;

  late Future<void> _loading = _load();

  /// One key per new highlight: a retried save never makes a second one.
  final String _requestId = newStoryRequestId();
  bool _busy = false;

  bool get _isNew => widget.highlightId == null;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_isNew) return;
    final StoriesRepository repo = ref.read(storiesRepositoryProvider);
    final int? me = ref.read(authControllerProvider).user?.id;
    final List<StoryHighlight> all =
        me == null ? const <StoryHighlight>[] : await repo.highlights(me);
    final StoryHighlight? h =
        all.where((StoryHighlight x) => x.id == widget.highlightId).firstOrNull;
    if (h == null) throw ApiException('Öne çıkan bulunamadı.');
    List<int> items = const <int>[];
    if (h.count > 0) {
      final ({String title, StoryGroup group}) r = await repo.highlight(h.id);
      items = <int>[for (final StoryItem s in r.group.stories) s.id];
    }
    _origTitle = h.title;
    _origItems = items.toSet();
    _origCover = h.coverStoryId;
    _title.text = h.title;
    _selected
      ..clear()
      ..addAll(items);
    _cover = h.coverStoryId;
  }

  void _toggle(int id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
      if (!_selected.contains(_cover)) _cover = _selected.firstOrNull;
    });
  }

  bool get _canSave =>
      !_busy &&
      _title.text.trim().isNotEmpty &&
      _title.text.trim().length <= kHighlightTitleMax &&
      _selected.isNotEmpty;

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _refresh() {
    final int? me = ref.read(authControllerProvider).user?.id;
    if (me != null) ref.invalidate(highlightsProvider(me));
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _busy = true);
    final StoriesRepository repo = ref.read(storiesRepositoryProvider);
    final String title = _title.text.trim();
    try {
      if (_isNew) {
        await repo.createHighlight(title, List<int>.of(_selected),
            coverStoryId: _cover, requestId: _requestId);
      } else {
        final int id = widget.highlightId!;
        final List<int> add =
            _selected.where((int s) => !_origItems.contains(s)).toList();
        final List<int> remove =
            _origItems.where((int s) => !_selected.contains(s)).toList();
        if (add.isNotEmpty || remove.isNotEmpty) {
          await repo.editHighlightItems(id, add: add, remove: remove);
          _origItems = _selected.toSet();
        }
        final bool titleChanged = title != _origTitle;
        final bool coverChanged = _cover != null && _cover != _origCover;
        if (titleChanged || coverChanged) {
          await repo.updateHighlight(id,
              title: titleChanged ? title : null,
              coverStoryId: coverChanged ? _cover : null);
        }
      }
      _refresh();
      if (!mounted) return;
      _toast(_isNew ? 'Öne çıkan oluşturuldu.' : 'Değişiklikler kaydedildi.');
      Navigator.of(context).maybePop();
    } on ApiException catch (e) {
      _refresh(); // part of an edit may have landed: show the truth
      if (mounted) {
        // Floating, so it never covers the save button; retry keeps the key.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(e.message),
          action: SnackBarAction(label: 'Tekrar dene', onPressed: _save),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('Öne çıkan kaldırılsın mı?'),
        content: const Text(
            'Yalnız bu koleksiyon kaldırılır; içindeki hikâyeler arşivinde '
            'kalır.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Kaldır')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(storiesRepositoryProvider)
          .deleteHighlight(widget.highlightId!);
      _refresh();
      if (!mounted) return;
      _toast('Öne çıkan kaldırıldı.');
      Navigator.of(context).maybePop();
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        leading: backOrHome(context),
        title: Text(_isNew ? 'Yeni öne çıkan' : 'Öne çıkanı düzenle'),
        actions: <Widget>[
          if (!_isNew)
            IconButton(
              tooltip: 'Öne çıkanı kaldır',
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: FutureBuilder<void>(
        future: _loading,
        builder: (BuildContext context, AsyncSnapshot<void> s) {
          if (s.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.hasError) {
            return _Retry(
              message: s.error is ApiException
                  ? (s.error! as ApiException).message
                  : 'Öne çıkan yüklenemedi.',
              onRetry: () => setState(() => _loading = _load()),
            );
          }
          return _form();
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _canSave ? _save : null,
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_isNew ? 'Oluştur' : 'Kaydet'),
          ),
        ),
      ),
    );
  }

  Widget _form() {
    final AsyncValue<List<ArchivedStory>> archive =
        ref.watch(storyArchiveProvider);
    final Map<int, ArchivedStory> byId = <int, ArchivedStory>{
      for (final ArchivedStory a in archive.value ?? const <ArchivedStory>[])
        a.id: a
    };
    return CustomScrollView(slivers: <Widget>[
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverToBoxAdapter(
          child: TextField(
            controller: _title,
            maxLength: kHighlightTitleMax,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Ad',
              hintText: 'Örn. Banyo işleri',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ),
      if (_selected.isNotEmpty) ...<Widget>[
        const SliverToBoxAdapter(child: _Label('Kapak')),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 76,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: <Widget>[
                for (final int id in _selected)
                  Semantics(
                    container: true,
                    button: true,
                    selected: id == _cover,
                    label: id == _cover ? 'Kapak (seçili)' : 'Kapak yap',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () => setState(() => _cover = id),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              width: 2,
                              color: id == _cover
                                  ? UstanomiTokens.accentAmber
                                  : Colors.transparent),
                        ),
                        child: _Cover(
                            url: byId[id]?.mediaUrl,
                            isVideo: byId[id]?.isVideo ?? false,
                            closeFriends: byId[id]?.closeFriends ?? false,
                            size: 60),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(
          child: _Label('Hikâyeler (${_selected.length} seçili)')),
      ...archive.when(
        loading: () => <Widget>[
          const SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()))),
        ],
        error: (Object e, _) => <Widget>[
          SliverToBoxAdapter(
            child: _Retry(
                message: e is ApiException ? e.message : 'Arşiv yüklenemedi.',
                onRetry: () => ref.invalidate(storyArchiveProvider)),
          ),
        ],
        data: (List<ArchivedStory> list) => <Widget>[
          if (list.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Text(
                    'Arşivinde hikâye yok. Önce bir hikâye paylaş; süresi '
                    'dolsa da burada kalır.',
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 120,
                    childAspectRatio: 9 / 16,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4),
                itemCount: list.length,
                itemBuilder: (BuildContext context, int i) => _ArchiveTile(
                  story: list[i],
                  order: _selected.indexOf(list[i].id),
                  onTap: () => _toggle(list[i].id),
                ),
              ),
            ),
        ],
      ),
    ]);
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(text,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: UstanomiTokens.textMuted)),
          TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
        ]),
      );
}

class _ArchiveTile extends ConsumerWidget {
  const _ArchiveTile(
      {required this.story, required this.order, required this.onTap});
  final ArchivedStory story;

  /// Position in the selection, -1 when not selected.
  final int order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool on = order >= 0;
    final bool remote = story.mediaUrl.startsWith('http');
    final Widget fallback = ColoredBox(
      color: UstanomiTokens.bgElevated,
      child: Icon(story.isVideo ? Icons.videocam_outlined : Icons.image,
          color: UstanomiTokens.textMuted),
    );
    final DateTime t = story.createdAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final String d = '${two(t.day)}.${two(t.month)}.${t.year}';
    return Semantics(
      container: true,
      button: true,
      selected: on,
      label: '${story.isVideo ? 'Video' : 'Fotoğraf'} hikâye'
          '${story.expired ? ', süresi doldu' : ''}'
          '${story.closeFriends ? ', yakın arkadaşlar' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(fit: StackFit.expand, children: <Widget>[
            if (remote && !story.isVideo)
              Image.network(story.mediaUrl,
                  fit: BoxFit.cover,
                  headers: storyMediaHeaders(ref, story.closeFriends),
                  errorBuilder: (_, __, ___) => fallback)
            else
              fallback,
            if (on) const ColoredBox(color: Color(0x66000000)),
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? UstanomiTokens.accentAmber : Colors.black38,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: on
                    ? Text('${order + 1}',
                        style: const TextStyle(
                            color: Colors.black,
                            fontSize: 12,
                            fontWeight: FontWeight.w800))
                    : null,
              ),
            ),
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: Wrap(spacing: 4, runSpacing: 2, children: <Widget>[
                if (story.closeFriends)
                  const _Tag('Yakın', UstanomiTokens.accentSecondary),
                if (story.expired) const _Tag('Arşiv', Colors.black54),
                _Tag(d, Colors.black54),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration:
            BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Text(text,
            style: const TextStyle(color: Colors.white, fontSize: 10)),
      );
}
