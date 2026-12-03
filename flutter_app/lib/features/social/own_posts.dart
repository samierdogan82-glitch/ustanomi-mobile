import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart';
import '../upload/upload_repository.dart';
import 'social_repository.dart';

/// Whether [video] belongs to the signed-in user: an upload from this device,
/// or a server post whose owner id / handle matches.
bool isOwnPost(FeedVideo video, AuthUser? me) {
  if (video.id.startsWith('local_')) return true;
  if (me == null) return false;
  if (video.proUserId != null && me.id > 0) return video.proUserId == me.id;
  final String handle = (me.handle ?? '').replaceFirst('@', '');
  return handle.isNotEmpty && handle == video.handle;
}

/// The signed-in user's posts for the profile grid. With a server: the social
/// profile by own handle (plus uploads from this session the server copy does
/// not list yet); in demo: this session's uploads.
final FutureProvider<List<FeedVideo>> myPostsProvider =
    FutureProvider<List<FeedVideo>>((Ref ref) async {
  final Map<String, FeedVideo?> overrides = ref.watch(postOverridesProvider);
  final List<FeedVideo> mine = ref.watch(myUploadsProvider);
  final AuthUser? me = ref.watch(authControllerProvider).user;
  final String handle = (me?.handle ?? '').replaceFirst('@', '');
  List<FeedVideo> posts = mine;
  if (ref.watch(apiClientProvider).isConfigured && handle.isNotEmpty) {
    List<FeedVideo> server = const <FeedVideo>[];
    try {
      server =
          (await ref.watch(socialRepositoryProvider).profile(handle)).posts;
    } on ApiException {
      // No social profile yet (customers, or a pro who never set one up):
      // the endpoint answers "Uzman bulunamadı." — show session uploads only.
    }
    final Set<String> known = server.map((FeedVideo v) => v.id).toSet();
    posts = <FeedVideo>[
      for (final FeedVideo v in mine)
        if (!known.contains(v.id)) v,
      ...server,
    ];
  }
  return PostOverrides.apply(overrides, posts);
});

/// Price typed in TL -> kuruş; null when not a number, 0 when empty.
///
/// Both "," and "." are accepted as the decimal mark (Android decimal
/// keyboards give "." even with a Turkish locale): the LAST separator is the
/// decimal mark, earlier ones are thousands grouping. A separator repeated
/// with the same character ("1.250.000") is grouping only.
/// "249,90" / "249.90" -> 24990, "1.250,50" / "1,250.50" -> 125050,
/// "1.250.000" -> 125000000, "250" -> 25000.
int? parsePriceKurus(String raw) {
  final String t = raw.trim().replaceAll('₺', '').replaceAll(' ', '');
  if (t.isEmpty) return 0;
  if (!RegExp(r'^\d+([.,]\d+)*$').hasMatch(t)) return null;
  final int lastSep = t.lastIndexOf(RegExp(r'[.,]'));
  String normalized;
  if (lastSep < 0) {
    normalized = t;
  } else {
    final String head = t.substring(0, lastSep);
    final String tail = t.substring(lastSep + 1);
    final bool sameSepRepeated = head.contains(t[lastSep]);
    normalized = sameSepRepeated
        ? (head + tail).replaceAll(RegExp(r'[.,]'), '')
        : '${head.replaceAll(RegExp(r'[.,]'), '')}.$tail';
  }
  final double? tl = double.tryParse(normalized);
  return tl == null ? null : (tl * 100).round();
}

/// Delete / edit own posts: server call first, then every list on screen
/// drops or replaces the post through [postOverridesProvider].
class OwnPostActions {
  OwnPostActions(this._ref);
  final Ref _ref;

  Future<void> delete(FeedVideo video) async {
    await _ref.read(socialRepositoryProvider).deletePost(video.id);
    _ref.read(postOverridesProvider.notifier).deleted(video.id);
  }

  Future<FeedVideo> update(FeedVideo video,
      {required String title,
      required String description,
      required int priceKurus}) async {
    final Map<String, String> errors = validatePostEdit(
        title: title, description: description, priceKurus: priceKurus);
    if (errors.isNotEmpty) throw ApiException(errors.values.first);
    await _ref.read(socialRepositoryProvider).updatePost(video.id,
        title: title, description: description, priceKurus: priceKurus);
    final FeedVideo updated = video.copyWith(
        title: title.trim(),
        description: description.trim(),
        startingPriceKurus: priceKurus);
    _ref.read(postOverridesProvider.notifier).edited(updated);
    return updated;
  }
}

final Provider<OwnPostActions> ownPostActionsProvider =
    Provider<OwnPostActions>((Ref ref) => OwnPostActions(ref));

/// "⋯" sheet for an own post: edit (form sheet) or delete (confirm dialog).
/// Opens on the root navigator so it covers the floating tab bar.
Future<void> showOwnPostSheet(
    BuildContext context, WidgetRef ref, FeedVideo video) async {
  final String? choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    builder: (BuildContext context) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: const Text('Düzenle'),
          subtitle: const Text('Başlık, açıklama ve başlangıç fiyatı'),
          onTap: () => Navigator.of(context).pop('edit'),
        ),
        ListTile(
          leading:
              Icon(Icons.delete_outline, color: context.colors.accentCoral),
          title:
              Text('Sil', style: TextStyle(color: context.colors.accentCoral)),
          onTap: () => Navigator.of(context).pop('delete'),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'edit') {
    await showEditPostSheet(context, ref, video);
  } else if (choice == 'delete') {
    await confirmDeletePost(context, ref, video);
  }
}

/// Confirms, deletes, and reports the result as a snackbar.
Future<bool> confirmDeletePost(
    BuildContext context, WidgetRef ref, FeedVideo video) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Paylaşım silinsin mi?'),
      content: const Text(
          'Video akıştan ve profilinden kaldırılır. Beğeniler ve yorumlar da silinir.'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
              backgroundColor: context.colors.accentCoral),
          child: const Text('Sil'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final Color errorColor = context.colors.accentCoral;
  try {
    await ref.read(ownPostActionsProvider).delete(video);
    messenger?.showSnackBar(const SnackBar(content: Text('Paylaşım silindi.')));
    return true;
  } on ApiException catch (e) {
    messenger?.showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: errorColor));
    return false;
  }
}

/// Bottom-sheet form: title, description, starting price (TL).
Future<FeedVideo?> showEditPostSheet(
        BuildContext context, WidgetRef ref, FeedVideo video) =>
    showModalBottomSheet<FeedVideo>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: EditPostForm(video: video),
      ),
    );

class EditPostForm extends ConsumerStatefulWidget {
  const EditPostForm({super.key, required this.video});
  final FeedVideo video;

  @override
  ConsumerState<EditPostForm> createState() => _EditPostFormState();
}

class _EditPostFormState extends ConsumerState<EditPostForm> {
  late final TextEditingController _title = TextEditingController(
      text: widget.video.title.isEmpty
          ? widget.video.caption
          : widget.video.title);
  late final TextEditingController _description = TextEditingController(
      text: widget.video.title.isEmpty ? '' : widget.video.caption);
  late final TextEditingController _price = TextEditingController(
      text: widget.video.startingPriceKurus == 0
          ? ''
          : (widget.video.startingPriceKurus / 100)
              .toStringAsFixed(2)
              .replaceAll('.', ','));
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final int? price = parsePriceKurus(_price.text);
    final Map<String, String> errors = <String, String>{
      ...validatePostEdit(
          title: _title.text,
          description: _description.text,
          priceKurus: price ?? -1),
      if (price == null) 'price': 'Fiyatı sayı olarak girin.',
    };
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _busy = true);
    final NavigatorState nav = Navigator.of(context);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    try {
      final FeedVideo updated = await ref.read(ownPostActionsProvider).update(
          widget.video,
          title: _title.text,
          description: _description.text,
          priceKurus: price!);
      messenger?.showSnackBar(
          const SnackBar(content: Text('Paylaşım güncellendi.')));
      nav.pop(updated);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _errors = <String, String>{'form': e.message};
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text('Paylaşımı düzenle',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            maxLength: 180,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
                labelText: 'Başlık', errorText: _errors['title']),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            maxLength: 1500,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
                labelText: 'Açıklama', errorText: _errors['description']),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Başlangıç fiyatı (₺)',
              helperText: widget.video.startingPriceKurus == 0
                  ? 'İsteğe bağlı'
                  : 'Şu an: ${UstanomiDomain.formatMoneyFromKurus(widget.video.startingPriceKurus)}',
              errorText: _errors['price'],
            ),
          ),
          if (_errors['form'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_errors['form']!,
                  style: TextStyle(color: context.colors.accentCoral)),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}
