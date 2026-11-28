import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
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

  MessagesRepository get _repo => ref.read(messagesRepositoryProvider);
  int get _lastId => _messages
      .where((ChatMessage m) => m.id > 0)
      .fold<int>(0, (int a, ChatMessage m) => m.id > a ? m.id : a);

  @override
  void initState() {
    super.initState();
    _threadCode = widget.threadCode;
    _other = widget.other;
    _load();
    final Duration? every = widget.pollInterval;
    if (every != null) {
      _poll = Timer.periodic(every, (_) => _fetchNew());
    }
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

  Future<void> _fetchNew() async {
    final String? code = _threadCode;
    if (code == null || !mounted || !TickerMode.valuesOf(context).enabled) {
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

  Future<void> _send() async {
    final String body = _input.text.trim();
    final int? to = widget.recipientUserId ?? _other?.userId;
    if (body.isEmpty || to == null) return;
    final ChatMessage pending = ChatMessage(
        id: _tempId--,
        body: _revealed ? body : maskContactInfo(body),
        mine: true,
        createdAt: DateTime.now(),
        pending: true);
    _input.clear();
    setState(() => _messages.add(pending));
    _afterNewMessages();
    try {
      final SendResult r = await _repo.send(to, body);
      if (!mounted) return;
      setState(() {
        _threadCode ??= r.threadCode;
        final int i = _messages.indexOf(pending);
        if (i >= 0) _messages[i] = r.message;
      });
      if (r.masked) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'İletişim bilgileri, ödeme güvenli havuza alınınca görünür.')));
      }
      ref.invalidate(inboxProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _messages.remove(pending));
      _input.text = body;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Blocks the other party after confirmation and leaves the chat.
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
                backgroundColor: UstanomiTokens.accentCoral),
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

  /// Long-press on the other party's message: offers to report it
  /// (spam / harassment) through the shared moderation sheet.
  Future<void> _messageActions(ChatMessage m) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: UstanomiTokens.bgSurface,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          ListTile(
            leading: const Icon(Icons.flag_outlined,
                color: UstanomiTokens.accentCoral),
            title: const Text('Şikâyet et'),
            subtitle: const Text('Spam, taciz veya uygunsuz içerik'),
            onTap: () => Navigator.of(sheet).pop('report'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (action != 'report' || !mounted) return;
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
        backgroundColor: UstanomiTokens.bgPrimary,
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
              backgroundColor: UstanomiTokens.bgElevated,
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
                  size: 16, color: UstanomiTokens.accentPrimary),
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
              },
              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'block', child: Text('Engelle')),
              ],
            ),
        ],
      ),
      body: Column(children: <Widget>[
        if (!_revealed && !gone)
          Container(
            width: double.infinity,
            color: UstanomiTokens.bgElevated,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: const Row(children: <Widget>[
              Icon(Icons.shield_outlined,
                  size: 16, color: UstanomiTokens.accentAmber),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Güvenliğin için telefon ve IBAN, ödeme havuza alınana kadar gizlenir.',
                  style:
                      TextStyle(fontSize: 12, color: UstanomiTokens.textMuted),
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
                          style:
                              const TextStyle(color: UstanomiTokens.textMuted)))
                  : _messages.isEmpty
                      ? const Center(
                          child: Text('İlk mesajı sen gönder.',
                              style:
                                  TextStyle(color: UstanomiTokens.textMuted)))
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (BuildContext context, int i) {
                            final ChatMessage m = _messages[i];
                            // Only the other party's saved messages can be reported.
                            // A deleted account's messages are blank; nothing left to report.
                            return _Bubble(
                              message: m,
                              onLongPress: m.mine || m.id <= 0 || gone
                                  ? null
                                  : () => _messageActions(m),
                            );
                          },
                        ),
        ),
        if (warn)
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Text(
              'Numara / IBAN / e-posta gönderilince gizlenecek.',
              style: TextStyle(fontSize: 12, color: UstanomiTokens.accentAmber),
            ),
          ),
        if (gone)
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              color: UstanomiTokens.bgElevated,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: const Row(children: <Widget>[
                Icon(Icons.person_off_outlined,
                    size: 16, color: UstanomiTokens.textMuted),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bu kullanıcı hesabını sildi. Mesaj gönderilemez.',
                    style: TextStyle(
                        fontSize: 12, color: UstanomiTokens.textMuted),
                  ),
                ),
              ]),
            ),
          )
        else
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 8),
              child: Row(children: <Widget>[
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
                  onPressed: _input.text.trim().isEmpty ? null : _send,
                  icon: const Icon(Icons.send_rounded,
                      color: UstanomiTokens.accentAmber),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.onLongPress});
  final ChatMessage message;

  /// Set only for the other party's messages; opens the message actions.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    // The server blanks a deleted account's messages; keep the slot readable.
    final bool blank = message.body.isEmpty;
    return Align(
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
                  mine ? UstanomiTokens.accentAmber : UstanomiTokens.bgElevated,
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
                Text(blank ? kDeletedMessageLabel : message.body,
                    style: TextStyle(
                        fontStyle: blank ? FontStyle.italic : null,
                        color: blank
                            ? UstanomiTokens.textMuted
                            : mine
                                ? UstanomiTokens.bgPrimary
                                : UstanomiTokens.textPrimary)),
                const SizedBox(height: 2),
                Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  Text(chatTimeLabel(message.createdAt),
                      style: TextStyle(
                          fontSize: 10,
                          color: mine
                              ? UstanomiTokens.bgPrimary.withValues(alpha: 0.6)
                              : UstanomiTokens.textMuted)),
                  if (message.pending) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(Icons.schedule,
                        size: 11,
                        color: UstanomiTokens.bgPrimary.withValues(alpha: 0.6)),
                  ],
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
