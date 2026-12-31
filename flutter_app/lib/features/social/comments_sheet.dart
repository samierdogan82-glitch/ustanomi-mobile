import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/feed_models.dart' show formatCompactCount;
import '../moderation/report_sheet.dart';
import '../auth/auth_controller.dart';
import 'block_actions.dart';
import 'linked_text.dart';
import 'social_controller.dart';
import 'social_models.dart';
import 'social_repository.dart';

/// [isOwner]: the viewer owns the video, so they may pin a comment.
/// Emoji row above the comment box; tapping one appends it to the text.
const List<String> kQuickReactions = <String>[
  '👏',
  '🔥',
  '👍',
  '😍',
  '💪',
  '🙏',
  '😂',
  '🤩'
];

Future<void> showCommentsSheet(BuildContext context, String postId,
    {bool isOwner = false, String? subtitle}) {
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext context) => Theme(
      data: rootTheme,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: c.textPrimary),
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: CommentsSheet(
              postId: postId,
              isOwner: isOwner,
              subtitle: subtitle,
            ),
          ),
        ),
      ),
    ),
  );
}

class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({
    super.key,
    required this.postId,
    this.isOwner = false,
    this.subtitle,
  });
  final String postId;
  final bool isOwner;
  final String? subtitle;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  List<VideoComment>? _comments;
  String? _error;
  bool _sending = false;

  /// Loaded replies per top-level comment id; present = expanded.
  final Map<int, List<VideoComment>> _replies = <int, List<VideoComment>>{};
  final Set<int> _loadingReplies = <int>{};

  /// The comment the next send answers (shown above the input).
  VideoComment? _replyTo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  SocialRepository get _repo => ref.read(socialRepositoryProvider);

  void _toast(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Future<void> _load() async {
    try {
      final List<VideoComment> c = await _repo.comments(widget.postId);
      if (mounted) setState(() => _comments = c);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _toggleReplies(VideoComment top) async {
    if (_replies.containsKey(top.id)) {
      setState(() => _replies.remove(top.id));
      return;
    }
    if (_loadingReplies.contains(top.id)) return;
    setState(() => _loadingReplies.add(top.id));
    try {
      final List<VideoComment> r = await _repo.replies(top.id);
      if (mounted) setState(() => _replies[top.id] = r);
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _loadingReplies.remove(top.id));
    }
  }

  void _startReply(VideoComment c) {
    setState(() => _replyTo = c);
    _focus.requestFocus();
  }

  /// Replaces [c] wherever it is (top level or inside a reply list).
  void _replace(VideoComment c) {
    setState(() {
      _comments = <VideoComment>[
        for (final VideoComment x in _comments ?? const <VideoComment>[])
          x.id == c.id ? c : x
      ];
      final int? parent = c.parentId;
      final List<VideoComment>? r = parent == null ? null : _replies[parent];
      if (parent != null && r != null) {
        _replies[parent] = <VideoComment>[
          for (final VideoComment x in r) x.id == c.id ? c : x
        ];
      }
    });
  }

  Future<void> _send() async {
    final String body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    final VideoComment? to = _replyTo;
    setState(() => _sending = true);
    try {
      final VideoComment c =
          await _repo.addComment(widget.postId, body, parentId: to?.id);
      ref.read(commentDeltasProvider.notifier).bump(widget.postId, 1);
      _input.clear();
      if (!mounted) return;
      setState(() {
        _replyTo = null;
        final int? root = c.parentId;
        if (root == null) {
          _comments = <VideoComment>[c, ...?_comments];
        } else {
          // Show the new reply under its thread, opened.
          _replies[root] = <VideoComment>[...?_replies[root], c];
          _comments = <VideoComment>[
            for (final VideoComment x in _comments ?? const <VideoComment>[])
              x.id == root ? x.copyWith(repliesCount: x.repliesCount + 1) : x
          ];
        }
      });
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleLike(VideoComment c) async {
    final bool on = !c.likedByMe;
    HapticFeedback.selectionClick();
    _replace(
        c.copyWith(likedByMe: on, likesCount: c.likesCount + (on ? 1 : -1)));
    try {
      await _repo.setCommentLike(c.id, on: on);
    } on ApiException catch (e) {
      _replace(c);
      _toast(e.message);
    }
  }

  Future<void> _togglePin(VideoComment c) async {
    final bool on = !c.pinned;
    try {
      await _repo.pinComment(c.id, on: on);
      if (!mounted) return;
      setState(() {
        final List<VideoComment> next = <VideoComment>[
          for (final VideoComment x in _comments ?? const <VideoComment>[])
            x.copyWith(pinned: on && x.id == c.id)
        ];
        // The pinned one moves to the top; the rest keep their order.
        next.sort((VideoComment a, VideoComment b) =>
            (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0));
        _comments = next;
      });
      _toast(on ? 'Yorum sabitlendi.' : 'Sabitleme kaldırıldı.');
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _delete(VideoComment c) async {
    try {
      await _repo.deleteComment(c.id);
      // A top-level comment takes its replies with it.
      ref
          .read(commentDeltasProvider.notifier)
          .bump(widget.postId, c.isReply ? -1 : -(1 + c.repliesCount));
      if (!mounted) return;
      setState(() {
        final int? parent = c.parentId;
        if (parent == null) {
          _comments =
              _comments?.where((VideoComment x) => x.id != c.id).toList();
          _replies.remove(c.id);
        } else {
          _replies[parent] = <VideoComment>[
            for (final VideoComment x
                in _replies[parent] ?? const <VideoComment>[])
              if (x.id != c.id) x
          ];
          _comments = <VideoComment>[
            for (final VideoComment x in _comments ?? const <VideoComment>[])
              x.id == parent
                  ? x.copyWith(
                      repliesCount: x.repliesCount > 0 ? x.repliesCount - 1 : 0)
                  : x
          ];
        }
        if (_replyTo?.id == c.id) _replyTo = null;
      });
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  CommentTile _tile(VideoComment c) => CommentTile(
        comment: c,
        canPin: widget.isOwner && !c.isReply,
        onReply: () => _startReply(c),
        onLike: () => _toggleLike(c),
        onDelete: () => _delete(c),
        onPin: () => _togglePin(c),
        onBlockAuthor: !c.mine &&
                c.authorUserId != null &&
                ref.read(authControllerProvider).isLoggedIn
            ? () => _blockAuthor(c)
            : null,
      );

  /// Blocks the comment's author and reloads: their comments vanish.
  Future<void> _blockAuthor(VideoComment c) async {
    final bool done = await confirmAndBlock(context, ref,
        userId: c.authorUserId!, displayName: c.authorHandle ?? c.authorName);
    if (done && mounted) {
      _replies.clear();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<VideoComment>? list = _comments;
    final int total = list == null
        ? 0
        : list.length +
            list.fold<int>(0, (int s, VideoComment c) => s + c.repliesCount);
    final VideoComment? to = _replyTo;
    final UstanomiColors c = context.colors;
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  list == null ? 'Yorumlar' : '$total yorum',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    color: c.textPrimary,
                  ),
                ),
                if (widget.subtitle != null &&
                    widget.subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: c.borderSubtle),
          Expanded(
            child: _error != null
                ? Center(
                    child: Text(_error!,
                        style: TextStyle(color: context.colors.textMuted)))
                : list == null
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                        ? Center(
                            child: Text('İlk yorumu sen yaz.',
                                style:
                                    TextStyle(color: context.colors.textMuted)))
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: list.length,
                            itemBuilder: (BuildContext context, int i) {
                              final VideoComment c = list[i];
                              final List<VideoComment>? replies =
                                  _replies[c.id];
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  _tile(c),
                                  if (replies != null)
                                    for (final VideoComment r in replies)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(left: 44),
                                        child: _tile(r),
                                      ),
                                  if (c.repliesCount > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 60),
                                      child: TextButton(
                                        onPressed: () => _toggleReplies(c),
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              context.colors.textMuted,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: _loadingReplies.contains(c.id)
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2))
                                            : Text(replies == null
                                                ? '${c.repliesCount} yanıtı gör'
                                                : 'Yanıtları gizle'),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
          ),
          const Divider(height: 1),
          if (to != null)
            Container(
              color: context.colors.bgElevated,
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(children: <Widget>[
                Expanded(
                  child: Text(
                    '${to.authorHandle ?? to.authorName} kişisine yanıt veriliyor',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.colors.textMuted, fontSize: 12),
                  ),
                ),
                IconButton(
                  tooltip: 'Yanıtı iptal et',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() => _replyTo = null),
                ),
              ]),
            ),
          // One-tap reactions: the emoji lands in the box, send stays explicit.
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: <Widget>[
                for (final String e in kQuickReactions)
                  Semantics(
                    button: true,
                    label: 'Tepki $e',
                    child: InkResponse(
                      radius: 22,
                      onTap: () {
                        final String t = _input.text;
                        _input.text =
                            t.isEmpty || t.endsWith(' ') ? '$t$e' : '$t $e';
                        _input.selection =
                            TextSelection.collapsed(offset: _input.text.length);
                        _focus.requestFocus();
                        setState(() {});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        child: Center(
                            child:
                                Text(e, style: const TextStyle(fontSize: 22))),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(children: <Widget>[
                    Icon(Icons.create_outlined, size: 18, color: c.amberText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: to == null ? 'Yorumunu yaz…' : 'Yanıt yaz…',
                          counterText: '',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Tooltip(
                    message: 'Gönder',
                    child: FilledButton(
                      onPressed:
                          _input.text.trim().isEmpty || _sending ? null : _send,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      child: _sending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Gönder'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ]);
  }
}

/// One comment: author, time, body, "Yanıtla", and a heart with its count.
class CommentTile extends StatelessWidget {
  const CommentTile({
    super.key,
    required this.comment,
    required this.onReply,
    required this.onLike,
    required this.onDelete,
    required this.onPin,
    this.canPin = false,
    this.onBlockAuthor,
  });

  /// Readers may block the author from here (null: own comment or guest).
  final VoidCallback? onBlockAuthor;

  final VideoComment comment;
  final VoidCallback onReply;
  final VoidCallback onLike;
  final VoidCallback onDelete;
  final VoidCallback onPin;
  final bool canPin;

  @override
  Widget build(BuildContext context) {
    final VideoComment c = comment;
    final TextStyle muted =
        TextStyle(color: context.colors.textMuted, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 2),
      child:
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        CircleAvatar(
          radius: c.isReply ? 12 : 16,
          backgroundColor: context.colors.bgElevated,
          child: Text(
            c.authorName.isEmpty ? '?' : c.authorName.characters.first,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (c.pinned)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(children: <Widget>[
                    Icon(Icons.push_pin,
                        size: 12, color: context.colors.amberText),
                    const SizedBox(width: 3),
                    Text('Sabitlendi',
                        style: TextStyle(
                            color: context.colors.amberText, fontSize: 11)),
                  ]),
                ),
              Row(children: <Widget>[
                Flexible(
                  child: Text(c.authorHandle ?? c.authorName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: context.colors.textPrimary)),
                ),
                const SizedBox(width: 6),
                Text(relativeTimeTr(c.createdAt), style: muted),
              ]),
              const SizedBox(height: 2),
              LinkedText(c.body,
                  style: TextStyle(color: context.colors.textPrimary)),
              Row(children: <Widget>[
                TextButton(
                  onPressed: onReply,
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.textMuted,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 32),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Yanıtla', style: TextStyle(fontSize: 12)),
                ),
                const Spacer(),
                PopupMenuButton<String>(
                  tooltip: 'Seçenekler',
                  icon: const Icon(Icons.more_horiz, size: 18),
                  onSelected: (String v) => switch (v) {
                    'delete' => onDelete(),
                    'pin' => onPin(),
                    'block' => onBlockAuthor?.call(),
                    _ => showReportSheet(context,
                        targetType: 'COMMENT', targetId: '${c.id}'),
                  },
                  itemBuilder: (_) => <PopupMenuEntry<String>>[
                    if (canPin)
                      PopupMenuItem<String>(
                          value: 'pin',
                          child: Text(
                              c.pinned ? 'Sabitlemeyi kaldır' : 'Sabitle')),
                    if (c.mine)
                      const PopupMenuItem<String>(
                          value: 'delete', child: Text('Sil'))
                    else ...<PopupMenuEntry<String>>[
                      const PopupMenuItem<String>(
                          value: 'report', child: Text('Şikâyet et')),
                      if (onBlockAuthor != null)
                        const PopupMenuItem<String>(
                            value: 'block', child: Text('Yazarı engelle')),
                    ],
                  ],
                ),
              ]),
            ],
          ),
        ),
        // Heart + count on the right, TikTok style.
        Semantics(
          button: true,
          label: c.likedByMe ? 'Yorum beğenisini kaldır' : 'Yorumu beğen',
          child: InkResponse(
            onTap: onLike,
            radius: 22,
            child: SizedBox(
              width: 44,
              child: Column(children: <Widget>[
                const SizedBox(height: 6),
                Icon(c.likedByMe ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: c.likedByMe
                        ? context.colors.accentCoral
                        : context.colors.textMuted),
                if (c.likesCount > 0)
                  Text(formatCompactCount(c.likesCount), style: muted),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
