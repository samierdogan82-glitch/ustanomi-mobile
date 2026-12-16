import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/poster_image.dart';
import '../moderation/report_sheet.dart';
import '../social/social_repository.dart';
import 'messages_models.dart';
import 'messages_repository.dart';

/// How often an open chat asks for new messages (until push is configured).
const Duration kChatPollInterval = Duration(seconds: 4);

/// Shown in place of a message whose body the server blanked (account deleted).
const String kDeletedMessageLabel = 'Mesaj silindi';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    this.threadCode,
    this.recipientUserId,
    this.other,
    this.pollInterval = kChatPollInterval,
  });

  /// Existing thread; null when starting a new chat from a profile.
  final String? threadCode;
  final int? recipientUserId;
  final ChatPerson? other;
  final Duration? pollInterval;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

/// Picks one photo for a chat message; null when cancelled. Overridable in
/// tests.
final Provider<Future<String?> Function()> chatPhotoPickerProvider =
    Provider<Future<String?> Function()>((Ref ref) {
  return () async {
    final XFile? f = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 2048, imageQuality: 90);
    return f?.path;
  };
});

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<ChatMessage> _messages = <ChatMessage>[];
  String? _threadCode;
  ChatPerson? _other;
  bool _revealed = false;
  bool _loading = true;
  String? _error;
  Timer? _poll;
  int _tempId = -1;

  /// The message the next send answers (quoted above the input).
  ChatMessage? _replyTo;
  bool _sendingPhoto = false;

  /// A message request for me: accept / delete / block on top.
  bool _isRequest = false;
  bool _muted = false;

  /// Older history exists before the first loaded message.
  bool _hasOlder = false;
  bool _loadingOlder = false;

  /// Polls run only while the app is in front: no battery and data spent on
  /// a chat nobody is looking at.
  static bool get _appInFront {
    final AppLifecycleState? s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  ChatReplyQuote? _quote(ChatMessage? m) => m == null
      ? null
      : ChatReplyQuote(
          id: m.id,
          preview: m.caption.isEmpty ? kDmPhotoPlaceholder : m.caption,
          senderUserId: m.mine ? 0 : (_other?.userId ?? 0));

  MessagesRepository get _repo => ref.read(messagesRepositoryProvider);
  int get _lastId => _messages
      .where((ChatMessage m) => m.id > 0)
      .fold<int>(0, (int a, ChatMessage m) => m.id > a ? m.id : a);

  @override
  void initState() {
    super.initState();
    _threadCode = widget.threadCode;
    _other = widget.other;
    _loadOrFindExisting();
    final Duration? every = widget.pollInterval;
    if (every != null) {
      _poll = Timer.periodic(every, (_) => _fetchNew());
    }
  }

  /// If starting a new chat, check if a thread already exists with this user.
  Future<void> _loadOrFindExisting() async {
    if (_threadCode != null) {
      await _load();
      return;
    }
    final int? userId = widget.recipientUserId;
    if (userId == null) {
      setState(() => _loading = false);
      return;
    }
    // Look for an existing thread with this user.
    try {
      final inbox = await _repo.inbox();
      ChatThread? existing;
      for (final ChatThread t in inbox.threads) {
        if (t.other.userId == userId) {
          existing = t;
          break;
        }
      }
      if (existing != null && mounted && context.mounted) {
        // Found an existing thread; navigate to it.
        context.go('/messages/${existing.threadCode}');
        return;
      }
    } catch (_) {
      // If lookup fails, proceed to create a new chat.
    }
    // No existing thread; show the new chat interface.
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final String? code = _threadCode;
    if (code == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final ThreadPage p = await _repo.thread(code);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(p.messages);
        _other = p.other ?? _other;
        _revealed = p.contactRevealed;
        _isRequest = p.isRequest;
        _hasOlder = p.hasMore;
        _muted = p.muted;
        _loading = false;
      });
      _afterNewMessages();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  /// Prepends the previous page of history (server beforeId).
  Future<void> _loadOlder() async {
    final String? code = _threadCode;
    if (code == null || _loadingOlder) return;
    final int first = _messages
        .where((ChatMessage m) => m.id > 0)
        .fold<int>(0, (int a, ChatMessage m) => a == 0 || m.id < a ? m.id : a);
    if (first == 0) return;
    setState(() => _loadingOlder = true);
    try {
      final ThreadPage p = await _repo.thread(code, beforeId: first);
      if (!mounted) return;
      final Set<int> known = _messages.map((ChatMessage m) => m.id).toSet();
      setState(() {
        _messages.insertAll(
            0, p.messages.where((ChatMessage m) => !known.contains(m.id)));
        _hasOlder = p.hasMore;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _fetchNew() async {
    final String? code = _threadCode;
    if (code == null ||
        !mounted ||
        !TickerMode.valuesOf(context).enabled ||
        !_appInFront) {
      return;
    }
    try {
      final ThreadPage p = await _repo.thread(code, afterId: _lastId);
      if (!mounted || p.messages.isEmpty) return;
      final Set<int> known = _messages.map((ChatMessage m) => m.id).toSet();
      setState(() => _messages
          .addAll(p.messages.where((ChatMessage m) => !known.contains(m.id))));
      _afterNewMessages();
    } on ApiException {
      // Next tick retries; the user is not interrupted for a missed poll.
    }
  }

  void _afterNewMessages() {
    final String? code = _threadCode;
    if (code != null && _lastId > 0) {
      _repo.markRead(code, _lastId).then((_) {
        if (mounted) ref.invalidate(inboxProvider);
      }).catchError((Object _) {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send({String? photoPath}) async {
    final String body = _input.text.trim();
    final int? to = widget.recipientUserId ?? _other?.userId;
    if ((body.isEmpty && photoPath == null) || to == null) return;
    final ChatMessage? replyTo = _replyTo;
    final ChatMessage pending = ChatMessage(
        id: _tempId--,
        body: _revealed ? body : maskContactInfo(body),
        mine: true,
        createdAt: DateTime.now(),
        pending: true,
        mediaUrl: photoPath,
        replyTo: _quote(replyTo));
    _input.clear();
    setState(() {
      _messages.add(pending);
      _replyTo = null;
    });
    _afterNewMessages();
    try {
      final String? token =
          photoPath == null ? null : await _repo.uploadPhoto(photoPath);
      final SendResult r = await _repo.send(to, body,
          replyToId: replyTo != null && replyTo.id > 0 ? replyTo.id : null,
          mediaToken: token);
      if (!mounted) return;
      setState(() {
        _threadCode ??= r.threadCode;
        // Replying accepts a request (the server sees I wrote).
        _isRequest = false;
        final int i = _messages.indexOf(pending);
        // The poll may have fetched the saved message meanwhile: then the
        // pending bubble simply goes, never a second copy.
        final bool polled =
            _messages.any((ChatMessage m) => m.id == r.message.id);
        if (i >= 0) {
          if (polled) {
            _messages.removeAt(i);
          } else {
            _messages[i] = r.message;
          }
        }
      });
      if (r.masked) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'İletişim bilgileri ödeme doğrulandığında görünür. Ödemen iş onaylanana kadar PayTR\'de bekler.')));
      }
      ref.invalidate(inboxProvider);
    } on Object catch (e) {
      // Also a failed photo read / upload: the bubble never stays "sending".
      if (!mounted) return;
      setState(() {
        _messages.remove(pending);
        _replyTo ??= replyTo;
      });
      _input.text = body;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessage(e))));
    }
  }

  /// Picks a photo and sends it, with the typed text as its caption.
  Future<void> _sendPhoto() async {
    if (_sendingPhoto) return;
    setState(() => _sendingPhoto = true);
    try {
      final String? path = await ref.read(chatPhotoPickerProvider)();
      if (path != null && mounted) await _send(photoPath: path);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Fotoğraflara erişim izni verilmedi.')));
      }
    } finally {
      if (mounted) setState(() => _sendingPhoto = false);
    }
  }

  /// Accepts (to the main box) or deletes (hidden until they write again).
  Future<void> _decideRequest({required bool accept}) async {
    final String? code = _threadCode;
    if (code == null) return;
    try {
      await _repo.decideRequest(code, accept: accept);
      ref.invalidate(inboxProvider);
      if (!mounted) return;
      if (accept) {
        setState(() => _isRequest = false);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('İstek silindi.')));
        Navigator.of(context).maybePop();
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// Sets / clears my reaction; tapping the same emoji again removes it.
  Future<void> _react(ChatMessage m, String emoji) async {
    final bool mineAlready =
        m.reactions.any((ChatReaction r) => r.mine && r.emoji == emoji);
    HapticFeedback.selectionClick();
    try {
      final List<ChatReaction> next =
          await _repo.react(m.id, mineAlready ? null : emoji);
      if (!mounted) return;
      setState(() {
        final int i = _messages.indexWhere((ChatMessage x) => x.id == m.id);
        if (i >= 0) _messages[i] = _messages[i].withReactions(next);
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// Blocks the other party after confirmation and leaves the chat.
  /// "Sessize al" / "Sesi aç": optimistic, rolled back when the server refuses.
  Future<void> _toggleMute() async {
    final String? code = _threadCode;
    if (code == null) return; // nothing sent yet: no thread to mute
    final bool next = !_muted;
    setState(() => _muted = next);
    try {
      await _repo.setMuted(code, muted: next);
      ref.invalidate(inboxProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(next
              ? 'Sohbet sessize alındı. Mesajlar gelir, bildirim gelmez.'
              : 'Sohbetin sesi açıldı.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _muted = !next);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _blockOther(ChatPerson o) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (BuildContext context) => AlertDialog(
        title: Text('${o.name} engellensin mi?'),
        content: const Text(
            'Birbirinize mesaj gönderemezsiniz; bu sohbet gelen kutundan kalkar.'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: context.colors.accentCoral),
            child: const Text('Engelle'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(socialRepositoryProvider).block(o.userId);
      if (!mounted) return;
      ref.invalidate(inboxProvider);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Hesap engellendi.')));
      Navigator.of(context).maybePop();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Long-press on a message: a reaction, "Yanıtla", and for the other
  /// party's messages "Şikâyet et" (spam / harassment, moderation sheet).
  Future<void> _messageActions(ChatMessage m) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              for (final String e in kDmReactions)
                Semantics(
                  button: true,
                  label: 'Tepki $e',
                  excludeSemantics: true,
                  selected: m.reactions
                      .any((ChatReaction r) => r.mine && r.emoji == e),
                  child: InkResponse(
                    onTap: () => Navigator.of(sheet).pop('react:$e'),
                    radius: 26,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(e, style: const TextStyle(fontSize: 28)),
                    ),
                  ),
                ),
            ],
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.reply),
            title: const Text('Yanıtla'),
            onTap: () => Navigator.of(sheet).pop('reply'),
          ),
          if (!m.mine)
            ListTile(
              leading:
                  Icon(Icons.flag_outlined, color: context.colors.accentCoral),
              title: const Text('Şikâyet et'),
              subtitle: const Text('Spam, taciz veya uygunsuz içerik'),
              onTap: () => Navigator.of(sheet).pop('report'),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    if (action.startsWith('react:')) {
      await _react(m, action.substring(6));
      return;
    }
    if (action == 'reply') {
      setState(() => _replyTo = m);
      return;
    }
    if (action != 'report') return;
    await showReportSheet(
      context,
      targetType: 'DM_MESSAGE',
      targetId: '${m.id}',
      successMessage: 'Şikâyetiniz alındı.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ChatPerson? o = _other;
    final bool gone = o?.isDeleted ?? false;
    final bool warn = !gone && !_revealed && containsContactInfo(_input.text);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: context.colors.bgPrimary,
        titleSpacing: 0,
        leading: backOrHome(context),
        title: InkWell(
          // A deleted account has no profile to open.
          onTap: o?.handle == null || gone
              ? null
              : () => context.push('/pro/${o!.handle!.replaceFirst('@', '')}'),
          child: Row(children: <Widget>[
            CircleAvatar(
              radius: 16,
              backgroundColor: context.colors.bgElevated,
              child: Text(
                  o == null || o.name.isEmpty ? '?' : o.name.characters.first),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(o?.name ?? 'Sohbet',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16)),
            ),
            if (o?.isVerified ?? false) ...<Widget>[
              const SizedBox(width: 4),
              const Icon(Icons.verified,
                  size: 16, color: UstanomiTokens.verified),
            ],
          ]),
        ),
        actions: <Widget>[
          if (o != null && !gone)
            PopupMenuButton<String>(
              tooltip: 'Daha fazla',
              icon: const Icon(Icons.more_vert),
              onSelected: (String v) {
                if (v == 'block') _blockOther(o);
                if (v == 'mute') _toggleMute();
              },
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (_threadCode != null)
                  PopupMenuItem<String>(
                      value: 'mute',
                      child: Text(_muted ? 'Sesi aç' : 'Sessize al')),
                const PopupMenuItem<String>(
                    value: 'block', child: Text('Engelle')),
              ],
            ),
        ],
      ),
      body: Column(children: <Widget>[
        if (_isRequest && o != null && !gone)
          Container(
            width: double.infinity,
            color: context.colors.bgElevated,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('${o.name} sana mesaj göndermek istiyor.',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                      'Kabul edersen ya da yanıtlarsan sohbet ana kutuna geçer.',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textMuted)),
                  const SizedBox(height: 8),
                  Row(children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _blockOther(o),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: context.colors.accentCoral),
                        child: const Text('Engelle'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _decideRequest(accept: false),
                        child: const Text('Sil'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _decideRequest(accept: true),
                        style: FilledButton.styleFrom(
                            backgroundColor: context.colors.accentAmber,
                            foregroundColor: context.colors.onAccent),
                        child: const Text('Kabul et'),
                      ),
                    ),
                  ]),
                ]),
          ),
        if (!_revealed && !gone)
          Container(
            width: double.infinity,
            color: context.colors.bgElevated,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(children: <Widget>[
              Icon(Icons.shield_outlined,
                  size: 16, color: context.colors.amberText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Güvenliğin için telefon ve IBAN, ödeme havuza alınana kadar gizlenir.',
                  style:
                      TextStyle(fontSize: 12, color: context.colors.textMuted),
                ),
              ),
            ]),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Text(_error!,
                          style: TextStyle(color: context.colors.textMuted)))
                  : _messages.isEmpty
                      ? Center(
                          child: Text('İlk mesajı sen gönder.',
                              style:
                                  TextStyle(color: context.colors.textMuted)))
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length + (_hasOlder ? 1 : 0),
                          itemBuilder: (BuildContext context, int i) {
                            if (_hasOlder && i == 0) {
                              return Center(
                                child: TextButton.icon(
                                  onPressed: _loadingOlder ? null : _loadOlder,
                                  icon: _loadingOlder
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Icon(Icons.history, size: 18),
                                  label: const Text('Daha eski mesajlar'),
                                ),
                              );
                            }
                            final ChatMessage m =
                                _messages[_hasOlder ? i - 1 : i];
                            // Saved messages get reactions / reply (and report,
                            // for the other party's); a deleted account's chat
                            // is read-only.
                            return _Bubble(
                              message: m,
                              onLongPress: m.id <= 0 || gone
                                  ? null
                                  : () => _messageActions(m),
                              onReaction: m.id <= 0 || gone
                                  ? null
                                  : (String e) => _react(m, e),
                            );
                          },
                        ),
        ),
        if (warn)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Text(
              'Numara / IBAN / e-posta gönderilince gizlenecek.',
              style: TextStyle(fontSize: 12, color: context.colors.amberText),
            ),
          ),
        if (gone)
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              color: context.colors.bgElevated,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: <Widget>[
                Icon(Icons.person_off_outlined,
                    size: 16, color: context.colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bu kullanıcı hesabını sildi. Mesaj gönderilemez.',
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textMuted),
                  ),
                ),
              ]),
            ),
          )
        else ...<Widget>[
          if (_replyTo != null)
            Container(
              color: context.colors.bgElevated,
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              child: Row(children: <Widget>[
                Icon(Icons.reply, size: 16, color: context.colors.amberText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Yanıt: ${_quote(_replyTo)!.preview}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textMuted),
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
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
              child: Row(children: <Widget>[
                IconButton(
                  tooltip: 'Fotoğraf gönder',
                  onPressed: _sendingPhoto ? null : _sendPhoto,
                  icon: Icon(Icons.image_outlined,
                      color: context.colors.amberText),
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Mesaj yaz…',
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Gönder',
                  onPressed: _input.text.trim().isEmpty ? null : () => _send(),
                  icon:
                      Icon(Icons.send_rounded, color: context.colors.amberText),
                ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.onLongPress, this.onReaction});
  final ChatMessage message;

  /// Opens the message actions (reactions, reply, report).
  final VoidCallback? onLongPress;

  /// Tapping a reaction chip toggles that reaction.
  final void Function(String emoji)? onReaction;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    // The server blanks a deleted account's messages; keep the slot readable.
    final bool blank = message.body.isEmpty && !message.isPhoto;
    final String text = message.caption;
    final ChatReplyQuote? q = message.replyTo;
    final Color muted = mine
        ? context.colors.onAccent.withValues(alpha: 0.6)
        : context.colors.textMuted;
    final Widget bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
        child: GestureDetector(
          onLongPress: onLongPress,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            decoration: BoxDecoration(
              color:
                  mine ? context.colors.accentAmber : context.colors.bgElevated,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(mine ? 16 : 4),
                bottomRight: Radius.circular(mine ? 4 : 16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                if (q != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border(left: BorderSide(color: muted, width: 3)),
                    ),
                    child: Text(q.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: muted)),
                  ),
                if (message.isPhoto)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxHeight: 260, minWidth: 120),
                      child: Semantics(
                        image: true,
                        label: 'Fotoğraf',
                        excludeSemantics: true,
                        child: PosterImage(
                            url: message.mediaUrl,
                            fit: BoxFit.cover,
                            fallback: const SizedBox(
                                width: 160,
                                height: 120,
                                child: Icon(Icons.image_outlined))),
                      ),
                    ),
                  ),
                if (text.isNotEmpty || blank)
                  Text(blank ? kDeletedMessageLabel : text,
                      style: TextStyle(
                          fontStyle: blank ? FontStyle.italic : null,
                          color: blank
                              ? context.colors.textMuted
                              : mine
                                  ? context.colors.onAccent
                                  : context.colors.textPrimary)),
                const SizedBox(height: 2),
                Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  Text(chatTimeLabel(message.createdAt),
                      style: TextStyle(
                          fontSize: 10,
                          color: mine
                              ? context.colors.onAccent.withValues(alpha: 0.6)
                              : context.colors.textMuted)),
                  if (message.pending) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(Icons.schedule,
                        size: 11,
                        color: context.colors.onAccent.withValues(alpha: 0.6)),
                  ],
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    if (message.reactions.isEmpty) return bubble;
    return Column(
      crossAxisAlignment:
          mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: <Widget>[
        bubble,
        Wrap(spacing: 4, children: <Widget>[
          for (final ChatReaction r in message.reactions)
            Semantics(
              button: onReaction != null,
              label: '${r.emoji} ${r.count}',
              excludeSemantics: true,
              child: InkWell(
                onTap: onReaction == null ? null : () => onReaction!(r.emoji),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.colors.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: r.mine
                            ? context.colors.accentAmber
                            : Colors.transparent),
                  ),
                  child: Text(r.count > 1 ? '${r.emoji} ${r.count}' : r.emoji,
                      style: const TextStyle(fontSize: 13)),
                ),
              ),
            ),
        ]),
      ],
    );
  }
}
