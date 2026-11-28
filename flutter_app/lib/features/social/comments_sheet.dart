import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../moderation/report_sheet.dart';
import 'social_controller.dart';
import 'social_models.dart';
import 'social_repository.dart';

Future<void> showCommentsSheet(BuildContext context, String postId) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: CommentsSheet(postId: postId),
      ),
    ),
  );
}

class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.postId});
  final String postId;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final TextEditingController _input = TextEditingController();
  List<VideoComment>? _comments;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  SocialRepository get _repo => ref.read(socialRepositoryProvider);

  Future<void> _load() async {
    try {
      final List<VideoComment> c = await _repo.comments(widget.postId);
      if (mounted) setState(() => _comments = c);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _send() async {
    final String body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final VideoComment c = await _repo.addComment(widget.postId, body);
      ref.read(commentDeltasProvider.notifier).bump(widget.postId, 1);
      _input.clear();
      if (mounted) {
        setState(() => _comments = <VideoComment>[c, ...?_comments]);
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(VideoComment c) async {
    try {
      await _repo.deleteComment(c.id);
      ref.read(commentDeltasProvider.notifier).bump(widget.postId, -1);
      if (mounted) {
        setState(() => _comments =
            _comments?.where((VideoComment x) => x.id != c.id).toList());
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<VideoComment>? list = _comments;
    return Column(children: <Widget>[
      Text(
        list == null ? 'Yorumlar' : '${list.length} yorum',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
      const SizedBox(height: 8),
      const Divider(height: 1),
      Expanded(
        child: _error != null
            ? Center(
                child: Text(_error!,
                    style: const TextStyle(color: UstanomiTokens.textMuted)))
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? const Center(
                        child: Text('İlk yorumu sen yaz.',
                            style: TextStyle(color: UstanomiTokens.textMuted)))
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: list.length,
                        itemBuilder: (BuildContext context, int i) =>
                            _CommentTile(
                          comment: list[i],
                          onDelete: () => _delete(list[i]),
                        ),
                      ),
      ),
      const Divider(height: 1),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(children: <Widget>[
            Expanded(
              child: TextField(
                controller: _input,
                maxLength: 500,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Yorum ekle…',
                  counterText: '',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Gönder',
              onPressed: _input.text.trim().isEmpty || _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send_rounded,
                      color: UstanomiTokens.accentAmber),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, required this.onDelete});
  final VideoComment comment;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: UstanomiTokens.bgElevated,
        child: Text(
          comment.authorName.isEmpty
              ? '?'
              : comment.authorName.characters.first,
          style: const TextStyle(fontSize: 13),
        ),
      ),
      title: Row(children: <Widget>[
        Flexible(
          child: Text(comment.authorHandle ?? comment.authorName,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        ),
        const SizedBox(width: 6),
        Text(relativeTimeTr(comment.createdAt),
            style:
                const TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
      ]),
      subtitle: Text(comment.body,
          style: const TextStyle(color: UstanomiTokens.textPrimary)),
      trailing: PopupMenuButton<String>(
        tooltip: 'Seçenekler',
        icon: const Icon(Icons.more_horiz, size: 18),
        onSelected: (String v) => v == 'delete'
            ? onDelete()
            : showReportSheet(context,
                targetType: 'COMMENT', targetId: '${comment.id}'),
        itemBuilder: (_) => <PopupMenuEntry<String>>[
          if (comment.mine)
            const PopupMenuItem<String>(value: 'delete', child: Text('Sil'))
          else
            const PopupMenuItem<String>(
                value: 'report', child: Text('Şikâyet et')),
        ],
      ),
    );
  }
}
