import 'dart:io' show File;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../moderation/report_sheet.dart';
import '../social/social_models.dart' show relativeTimeTr;
import 'highlights.dart';
import 'stories_models.dart';
import 'stories_repository.dart';
import 'story_playback.dart';
import 'story_sticker.dart';

/// Opens the full-screen viewer; refreshes the rail when it closes.
Future<void> openStoryViewer(
    BuildContext context, List<StoryGroup> groups, int groupIndex,
    {bool autoPlay = true, String? title}) async {
  if (groups.isEmpty) return;
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: true,
    barrierColor: Colors.black,
    transitionDuration: Motion.base,
    pageBuilder: (_, __, ___) => StoryViewerScreen(
        groups: groups,
        initialGroup: groupIndex,
        autoPlay: autoPlay,
        title: title),
    transitionsBuilder: (_, Animation<double> a, __, Widget child) =>
        FadeTransition(
      opacity: a,
      child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1)
              .animate(CurvedAnimation(parent: a, curve: Motion.enter)),
          child: child),
    ),
  ));
  // Seen state changed while watching: refresh the rings.
  if (context.mounted) {
    ProviderScope.containerOf(context).invalidate(storiesFeedProvider);
  }
}

class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({
    super.key,
    required this.groups,
    this.initialGroup = 0,
    this.autoPlay = true,
    this.title,
  });

  final List<StoryGroup> groups;

  /// A highlight's title, shown in place of the owner line.
  final String? title;
  final int initialGroup;

  /// Off in widget tests so the timer does not drive the test.
  final bool autoPlay;

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends ConsumerState<StoryViewerScreen>
    with SingleTickerProviderStateMixin {
  late final StoryPlayback _pb =
      StoryPlayback(widget.groups, groupIndex: widget.initialGroup);
  late final AnimationController _progress = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final PageController _pages =
      PageController(initialPage: widget.initialGroup);
  VideoPlayerController? _video;
  bool _paused = false;

  /// Poll results after my vote in this session, by story id.
  final Map<int, StoryPoll> _polls = <int, StoryPoll>{};
  final Set<int> _viewed = <int>{};

  @override
  void initState() {
    super.initState();
    _showCurrent();
  }

  @override
  void dispose() {
    _progress.dispose();
    _pages.dispose();
    _video?.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed) _advance();
  }

  Future<void> _showCurrent() async {
    final StoryItem s = _pb.story;
    _progress.stop();
    _progress.value = 0;
    _video?.dispose();
    _video = null;
    _markViewed(s.id);
    if (!mounted) return;
    setState(() {});

    if (s.isVideo && s.mediaUrl.isNotEmpty) {
      final VideoPlayerController c = s.isRemote
          ? VideoPlayerController.networkUrl(Uri.parse(s.mediaUrl),
              httpHeaders: _mediaHeaders(s))
          : VideoPlayerController.file(File(s.mediaUrl));
      _video = c;
      try {
        await c.initialize();
        if (!mounted || _video != c) return;
        setState(() {});
        _progress.duration =
            c.value.duration > Duration.zero ? c.value.duration : s.duration;
        await c.play();
      } on Object {
        if (!mounted || _video != c) return;
        _progress.duration = s.duration; // show caption, keep moving
      }
    } else {
      _progress.duration = s.duration;
    }
    if (widget.autoPlay && !_paused && mounted) _progress.forward();
  }

  void _markViewed(int id) {
    if (!_viewed.add(id)) return;
    ref
        .read(storiesRepositoryProvider)
        .markViewed(id)
        .catchError((Object _) {});
  }

  void _advance() {
    if (_pb.next()) {
      _syncPage();
      _showCurrent();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _back() {
    _pb.previous();
    _syncPage();
    _showCurrent();
  }

  void _syncPage() {
    if (_pages.hasClients && _pages.page?.round() != _pb.groupIndex) {
      _pages.jumpToPage(_pb.groupIndex);
    }
  }

  /// Close-friends media is served by an access-checked endpoint that
  /// needs the session cookie; public files need nothing.
  Map<String, String> _mediaHeaders(StoryItem s) {
    if (!s.closeFriends || !s.isRemote) return const <String, String>{};
    final Map<String, String> c = ref.read(apiClientProvider).sessionCookies;
    if (c.isEmpty) return const <String, String>{};
    return <String, String>{
      'Cookie': c.entries
          .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
          .join('; '),
    };
  }

  void _setPaused(bool v) {
    if (_paused == v) return;
    setState(() => _paused = v);
    if (v) {
      _progress.stop();
      _video?.pause();
    } else {
      _video?.play();
      if (widget.autoPlay) _progress.forward();
    }
  }

  Future<void> _vote(StoryItem s, int option) async {
    HapticFeedback.selectionClick();
    try {
      final StoryPoll p =
          await ref.read(storiesRepositoryProvider).vote(s.id, option);
      if (mounted) setState(() => _polls[s.id] = p);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// Question sticker: the story waits while the answer is typed.
  Future<void> _answer(StoryItem s) async {
    _setPaused(true);
    final String? body = await showDialog<String>(
      context: context,
      builder: (_) => _AnswerDialog(prompt: s.sticker?.text ?? 'Yanıt'),
    );
    if (body != null && body.isNotEmpty) {
      try {
        await ref.read(storiesRepositoryProvider).answer(s.id, body);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Yanıtın gönderildi.')));
        }
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
    if (mounted) _setPaused(false);
  }

  /// My question sticker: who answered what.
  Future<void> _showAnswers(StoryItem s) async {
    _setPaused(true);
    final Future<List<StoryAnswer>> load =
        ref.read(storiesRepositoryProvider).answers(s.id);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: UstanomiTokens.bgSurface,
      builder: (BuildContext sheet) => FutureBuilder<List<StoryAnswer>>(
        future: load,
        builder: (BuildContext context, AsyncSnapshot<List<StoryAnswer>> a) {
          if (!a.hasData) {
            return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()));
          }
          final List<StoryAnswer> list = a.data!;
          if (list.isEmpty) {
            return const Padding(
                padding: EdgeInsets.all(32),
                child: Text('Henüz yanıt yok.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: UstanomiTokens.textMuted)));
          }
          return ListView(shrinkWrap: true, children: <Widget>[
            for (final StoryAnswer x in list)
              ListTile(
                title: Text(x.body),
                subtitle: Text(x.handle ?? x.authorName),
              ),
          ]);
        },
      ),
    );
    if (mounted) _setPaused(false);
  }

  Future<void> _delete() async {
    final StoryItem s = _pb.story;
    _setPaused(true);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Hikâye silinsin mi?'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sil')),
        ],
      ),
    );
    if (ok != true) {
      _setPaused(false);
      return;
    }
    try {
      await ref.read(storiesRepositoryProvider).delete(s.id);
      if (mounted) Navigator.of(context).maybePop();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
        _setPaused(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final StoryGroup g = _pb.group;
    final StoryItem s = _pb.story;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (TapUpDetails d) {
          HapticFeedback.selectionClick();
          StoryPlayback.isBackTap(
                  d.localPosition.dx, MediaQuery.sizeOf(context).width)
              ? _back()
              : _advance();
        },
        onLongPressStart: (_) => _setPaused(true),
        onLongPressEnd: (_) => _setPaused(false),
        onVerticalDragEnd: (DragEndDetails d) {
          if ((d.primaryVelocity ?? 0) > 500) Navigator.of(context).maybePop();
        },
        child: PageView.builder(
          controller: _pages,
          itemCount: widget.groups.length,
          onPageChanged: (int i) {
            if (i != _pb.groupIndex) {
              _pb.jumpToGroup(i);
              _showCurrent();
            }
          },
          itemBuilder: (BuildContext context, int i) {
            final bool current = i == _pb.groupIndex;
            return Stack(fit: StackFit.expand, children: <Widget>[
              if (current)
                _Media(story: s, video: _video, headers: _mediaHeaders(s))
              else
                const ColoredBox(color: Colors.black),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: <double>[0, 0.2, 0.75, 1],
                      colors: <Color>[
                        Color(0x99000000),
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xB3000000)
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Column(children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: _ProgressBars(
                      count: g.stories.length,
                      index: current ? _pb.storyIndex : 0,
                      progress: _progress,
                    ),
                  ),
                  _Header(
                    group: g,
                    story: s,
                    title: widget.title,
                    onClose: () => Navigator.of(context).maybePop(),
                    onHighlight: g.isMe
                        ? () {
                            _setPaused(true);
                            showAddToHighlightSheet(context, ref, s.id)
                                .whenComplete(() {
                              if (mounted) _setPaused(false);
                            });
                          }
                        : null,
                    onMore: g.isMe
                        ? _delete
                        : () {
                            _setPaused(true);
                            showReportSheet(context,
                                    targetType: 'STORY', targetId: '${s.id}')
                                .whenComplete(() => _setPaused(false));
                          },
                  ),
                  const Spacer(),
                  if (s.caption.isNotEmpty && current)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                      child: Text(s.caption,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              shadows: <Shadow>[Shadow(blurRadius: 12)])),
                    ),
                ]),
              ),
              if (current && s.sticker != null)
                StickerOverlay(
                  sticker: s.sticker!,
                  poll: _polls[s.id] ?? s.poll,
                  isMine: g.isMe,
                  answerCount: s.answerCount,
                  onVote: (int i) => _vote(s, i),
                  onAnswer: () => _answer(s),
                  onShowAnswers: () => _showAnswers(s),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

class _Media extends StatelessWidget {
  const _Media(
      {required this.story,
      required this.video,
      this.headers = const <String, String>{}});
  final StoryItem story;
  final VideoPlayerController? video;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    if (story.mediaUrl.isEmpty) {
      return const DecoratedBox(
          decoration: BoxDecoration(gradient: UstanomiTokens.nightGradient));
    }
    if (story.isVideo) {
      final VideoPlayerController? c = video;
      if (c == null || !c.value.isInitialized) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2));
      }
      return FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
            width: c.value.size.width,
            height: c.value.size.height,
            child: VideoPlayer(c)),
      );
    }
    final ImageProvider img = story.isRemote
        ? NetworkImage(story.mediaUrl, headers: headers)
        : FileImage(File(story.mediaUrl)) as ImageProvider;
    return Image(
      image: img,
      fit: BoxFit.cover,
      loadingBuilder:
          (BuildContext context, Widget child, ImageChunkEvent? e) => e == null
              ? child
              : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.broken_image_outlined,
              color: Colors.white38, size: 48)),
    );
  }
}

class _ProgressBars extends StatelessWidget {
  const _ProgressBars(
      {required this.count, required this.index, required this.progress});
  final int count;
  final int index;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return Row(children: <Widget>[
      for (int i = 0; i < count; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: i == index
                  ? AnimatedBuilder(
                      animation: progress,
                      builder: (_, __) => LinearProgressIndicator(
                          value: progress.value,
                          minHeight: 3,
                          backgroundColor: Colors.white30,
                          color: Colors.white),
                    )
                  : LinearProgressIndicator(
                      value: i < index ? 1 : 0,
                      minHeight: 3,
                      backgroundColor: Colors.white30,
                      color: Colors.white),
            ),
          ),
        ),
    ]);
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.group,
    required this.story,
    required this.onClose,
    required this.onMore,
    this.onHighlight,
    this.title,
  });
  final StoryGroup group;
  final StoryItem story;
  final VoidCallback onClose;
  final VoidCallback onMore;
  final VoidCallback? onHighlight;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
      child: Row(children: <Widget>[
        CircleAvatar(
          radius: 16,
          backgroundColor: UstanomiTokens.accentAmber,
          child: Text(
              group.displayName.isEmpty
                  ? '?'
                  : group.displayName.characters.first,
              style: const TextStyle(
                  color: UstanomiTokens.bgPrimary,
                  fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Row(children: <Widget>[
            Flexible(
              child: Text(title ?? (group.isMe ? 'Hikâyen' : group.displayName),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
            ),
            if (group.isVerified) ...<Widget>[
              const SizedBox(width: 4),
              const Icon(Icons.verified,
                  size: 14, color: UstanomiTokens.accentPrimary),
            ],
            const SizedBox(width: 8),
            Text(relativeTimeTr(story.createdAt),
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            if (story.closeFriends) ...<Widget>[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: UstanomiTokens.accentSecondary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('Yakın Arkadaşlar',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ]),
        ),
        if (onHighlight != null)
          IconButton(
            tooltip: 'Öne Çıkanlar\'a ekle',
            onPressed: onHighlight,
            icon: const Icon(Icons.bookmark_add_outlined, color: Colors.white),
          ),
        IconButton(
          tooltip: group.isMe ? 'Hikâyeyi sil' : 'Şikâyet et',
          onPressed: onMore,
          icon: Icon(group.isMe ? Icons.delete_outline : Icons.flag_outlined,
              color: Colors.white),
        ),
        IconButton(
          tooltip: 'Kapat',
          onPressed: onClose,
          icon: const Icon(Icons.close, color: Colors.white),
        ),
      ]),
    );
  }
}

/// Answer box of a question sticker; owns its controller (it must outlive
/// the dialog's closing animation).
class _AnswerDialog extends StatefulWidget {
  const _AnswerDialog({required this.prompt});
  final String prompt;

  @override
  State<_AnswerDialog> createState() => _AnswerDialogState();
}

class _AnswerDialogState extends State<_AnswerDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.prompt),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 200,
        maxLines: 3,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Yanıtını yaz…'),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Vazgeç')),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(_text.text.trim()),
            child: const Text('Gönder')),
      ],
    );
  }
}
