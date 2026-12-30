import 'dart:io' show File;
import 'dart:math' show Random;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'stories_models.dart';
import 'stories_repository.dart';
import 'close_friends_screen.dart';
import 'story_sticker.dart';

class PickedStoryMedia {
  const PickedStoryMedia({required this.path, required this.isVideo});
  final String path;
  final bool isVideo;
}

/// (source, wantVideo) -> picked media; overridable in tests.
typedef StoryMediaPicker = Future<PickedStoryMedia?> Function(
    ImageSource source, bool video);

final Provider<StoryMediaPicker> storyMediaPickerProvider =
    Provider<StoryMediaPicker>((Ref ref) {
  return (ImageSource source, bool video) async {
    final ImagePicker picker = ImagePicker();
    final XFile? f = video
        ? await picker.pickVideo(source: source, maxDuration: kStoryVideoMax)
        : await picker.pickImage(
            source: source, maxWidth: 1440, imageQuality: 88);
    return f == null ? null : PickedStoryMedia(path: f.path, isVideo: video);
  };
});

class StoryUploadScreen extends ConsumerStatefulWidget {
  const StoryUploadScreen(
      {super.key, this.onPublished, this.showPreview = true});
  final void Function(StoryItem story)? onPublished;

  /// Off in widget tests (no native video player / file decoding there).
  final bool showPreview;

  @override
  ConsumerState<StoryUploadScreen> createState() => _StoryUploadScreenState();
}

class _StoryUploadScreenState extends ConsumerState<StoryUploadScreen> {
  PickedStoryMedia? _media;
  VideoPlayerController? _preview;
  Duration? _videoDuration;
  final TextEditingController _caption = TextEditingController();
  double? _progress;
  String? _error;

  /// Text, poll or question sticker shown on the story.
  StorySticker? _sticker;

  /// Everyone or my close-friends list.
  StoryAudience _audience = StoryAudience.everyone;

  /// Close-friends list is empty (null: not checked yet).
  bool? _closeFriendsEmpty;

  /// Retry key of this publish: one story however many times it is sent.
  String _requestId = newStoryRequestId();

  Future<void> _checkCloseFriends() async {
    try {
      final bool empty =
          (await ref.read(storiesRepositoryProvider).closeFriends()).isEmpty;
      if (mounted) setState(() => _closeFriendsEmpty = empty);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _setAudience(StoryAudience a) async {
    setState(() {
      _audience = a;
      _error = null;
    });
    if (a == StoryAudience.closeFriends) await _checkCloseFriends();
  }

  /// Opens the list over this screen; media and sticker stay as they were.
  Future<void> _editCloseFriends() async {
    await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(builder: (_) => const CloseFriendsScreen()));
    if (mounted) await _checkCloseFriends();
  }

  @override
  void dispose() {
    _preview?.dispose();
    _caption.dispose();
    super.dispose();
  }

  Future<void> _addSticker() async {
    final StickerType? type = await showModalBottomSheet<StickerType>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: UstanomiTokens.bgSurface,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          ListTile(
            leading: const Icon(Icons.text_fields),
            title: const Text('Metin'),
            onTap: () => Navigator.of(sheet).pop(StickerType.text),
          ),
          ListTile(
            leading: const Icon(Icons.poll_outlined),
            title: const Text('Anket'),
            subtitle: const Text('İki seçenekli oylama'),
            onTap: () => Navigator.of(sheet).pop(StickerType.poll),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Soru'),
            subtitle: const Text('Yanıtları yalnız sen görürsün'),
            onTap: () => Navigator.of(sheet).pop(StickerType.question),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (type == null || !mounted) return;
    final StorySticker? made = await showDialog<StorySticker>(
      context: context,
      useRootNavigator: true,
      builder: (_) => StickerEditorDialog(type: type),
    );
    if (made != null && mounted) setState(() => _sticker = made);
  }

  void _moveSticker(double by) {
    final StorySticker? st = _sticker;
    if (st == null) return;
    setState(() =>
        _sticker = st.copyWith(y: (st.y + by).clamp(0.1, 0.9).toDouble()));
  }

  Future<void> _pick(ImageSource source, bool video) async {
    setState(() => _error = null);
    PickedStoryMedia? m;
    try {
      m = await ref.read(storyMediaPickerProvider)(source, video);
    } on PlatformException {
      setState(() =>
          _error = 'Erişim izni verilmedi. Ayarlar’dan izin verebilirsiniz.');
      return;
    }
    if (m == null || !mounted) return;
    _requestId = newStoryRequestId(); // new media, new publish
    _preview?.dispose();
    _preview = null;
    _videoDuration = null;
    if (m.isVideo && widget.showPreview) {
      final VideoPlayerController c = VideoPlayerController.file(File(m.path));
      try {
        await c.initialize();
        await c.setLooping(true);
        await c.setVolume(0);
        await c.play();
        _preview = c;
        _videoDuration = c.value.duration;
      } on Object {
        await c.dispose();
      }
    }
    if (mounted) setState(() => _media = m);
  }

  Future<void> _publish() async {
    final PickedStoryMedia? m = _media;
    if (m == null || _progress != null) return;
    if (_audience == StoryAudience.closeFriends &&
        _closeFriendsEmpty != false) {
      if (_closeFriendsEmpty == null) await _checkCloseFriends();
      if (_closeFriendsEmpty != false) {
        setState(
            () => _error = 'Yakın arkadaş listen boş. Önce listeye kişi ekle.');
        return;
      }
    }
    if (m.isVideo && (_videoDuration ?? Duration.zero) > kStoryVideoMax) {
      setState(() => _error =
          'Hikâye videosu en fazla ${kStoryVideoMax.inSeconds} saniye olabilir.');
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final StoryItem s = await ref.read(storiesRepositoryProvider).publish(
        StoryDraft(
            filePath: m.path,
            isVideo: m.isVideo,
            caption: _caption.text,
            duration: _videoDuration,
            sticker: _sticker,
            audience: _audience,
            requestId: _requestId),
        onProgress: (double p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      ref.invalidate(storiesFeedProvider);
      _requestId = newStoryRequestId();
      HapticFeedback.mediumImpact();
      if (mounted) widget.onPublished?.call(s);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          // The list emptied meanwhile: show the "Kişi ekle" prompt.
          if (e.errorCode == kCloseFriendsEmpty) _closeFriendsEmpty = true;
        });
      }
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) =>
      DarkSurface(child: Builder(builder: _dark));

  Widget _dark(BuildContext context) {
    final PickedStoryMedia? m = _media;
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('Hikâye ekle'),
        actions: <Widget>[
          if (m != null)
            TextButton(
                onPressed: () => setState(() {
                      _preview?.dispose();
                      _preview = null;
                      _media = null;
                    }),
                child: const Text('Değiştir')),
        ],
      ),
      body: SafeArea(
        child: m == null ? _Picker(onPick: _pick, error: _error) : _details(m),
      ),
    );
  }

  Widget _details(PickedStoryMedia m) {
    final bool busy = _progress != null;
    return Column(children: <Widget>[
      Expanded(
        child: Stack(fit: StackFit.expand, children: <Widget>[
          if (!widget.showPreview)
            const DecoratedBox(
                decoration:
                    BoxDecoration(gradient: UstanomiTokens.nightGradient))
          else if (m.isVideo)
            (_preview != null && _preview!.value.isInitialized)
                ? FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                        width: _preview!.value.size.width,
                        height: _preview!.value.size.height,
                        child: VideoPlayer(_preview!)))
                : const Center(child: CircularProgressIndicator(strokeWidth: 2))
          else
            Image.file(File(m.path), fit: BoxFit.cover),
          if (_sticker != null) StickerOverlay(sticker: _sticker!),
          Positioned(
            top: 8,
            right: 8,
            child: Column(children: <Widget>[
              if (_sticker == null)
                IconButton.filledTonal(
                  tooltip: 'Çıkartma ekle',
                  onPressed: busy ? null : _addSticker,
                  icon: const Icon(Icons.emoji_emotions_outlined),
                )
              else ...<Widget>[
                IconButton.filledTonal(
                  tooltip: 'Çıkartmayı yukarı taşı',
                  onPressed: busy ? null : () => _moveSticker(-0.1),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton.filledTonal(
                  tooltip: 'Çıkartmayı aşağı taşı',
                  onPressed: busy ? null : () => _moveSticker(0.1),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton.filledTonal(
                  tooltip: 'Çıkartmayı kaldır',
                  onPressed:
                      busy ? null : () => setState(() => _sticker = null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ]),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: TextField(
              controller: _caption,
              enabled: !busy,
              maxLength: 200,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'Bir şeyler yaz…',
                counterText: '',
                fillColor: Colors.black.withValues(alpha: 0.45),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(children: <Widget>[
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: UstanomiTokens.accentCoral)),
            ),
          SegmentedButton<StoryAudience>(
            segments: const <ButtonSegment<StoryAudience>>[
              ButtonSegment<StoryAudience>(
                  value: StoryAudience.everyone,
                  icon: Icon(Icons.public),
                  label: Text('Herkes')),
              ButtonSegment<StoryAudience>(
                  value: StoryAudience.closeFriends,
                  icon: Icon(Icons.stars_rounded),
                  label: Text('Yakın Arkadaşlar')),
            ],
            selected: <StoryAudience>{_audience},
            // The selected segment is already filled; the check mark only
            // costs width (320 px screens overflowed).
            showSelectedIcon: false,
            onSelectionChanged:
                busy ? null : (Set<StoryAudience> s) => _setAudience(s.first),
          ),
          if (_audience == StoryAudience.closeFriends &&
              _closeFriendsEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: <Widget>[
                const Expanded(
                  child: Text('Yakın arkadaş listen boş.',
                      style: TextStyle(color: UstanomiTokens.accentAmber)),
                ),
                TextButton(
                    onPressed: busy ? null : _editCloseFriends,
                    child: const Text('Kişi ekle')),
              ]),
            )
          else if (_audience == StoryAudience.closeFriends)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                  onPressed: busy ? null : _editCloseFriends,
                  child: const Text('Listeyi düzenle')),
            ),
          const SizedBox(height: 10),
          if (busy) ...<Widget>[
            LinearProgressIndicator(
                value: _progress,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3)),
            const SizedBox(height: 8),
            Text('Paylaşılıyor… %${((_progress ?? 0) * 100).round()}',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
          ] else
            GradientPill(
              onTap: _publish,
              // Flexible: the label fits 320 px screens (it overflowed there).
              child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(Icons.auto_awesome),
                    SizedBox(width: 8),
                    Flexible(
                        child: Text('Hikâyeni paylaş',
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ]),
            ),
          const SizedBox(height: 6),
          const Text('24 saat sonra kendiliğinden kaybolur.',
              style: TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
        ]),
      ),
    ]);
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.onPick, this.error});
  final void Function(ImageSource, bool) onPick;
  final String? error;

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String label, VoidCallback onTap,
            {int index = 0}) =>
        EntranceAnimation(
          index: index,
          child: Pressable(
            child: OutlinedButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 22),
              label: Text(label),
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  alignment: Alignment.centerLeft),
            ),
          ),
        );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Icon(Icons.auto_awesome,
                    size: 56, color: UstanomiTokens.accentAmber),
                const SizedBox(height: 12),
                Text('Bugün ne yaptın?',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
                const Text(
                    'Fotoğraf ya da 15 saniyelik video; 24 saat görünür.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: UstanomiTokens.textMuted)),
                const SizedBox(height: 24),
                tile(Icons.photo_camera_outlined, 'Fotoğraf çek',
                    () => onPick(ImageSource.camera, false)),
                const SizedBox(height: 10),
                tile(Icons.videocam_outlined, 'Video çek',
                    () => onPick(ImageSource.camera, true),
                    index: 1),
                const SizedBox(height: 10),
                tile(Icons.photo_library_outlined, 'Galeriden fotoğraf',
                    () => onPick(ImageSource.gallery, false),
                    index: 2),
                const SizedBox(height: 10),
                tile(Icons.video_library_outlined, 'Galeriden video',
                    () => onPick(ImageSource.gallery, true),
                    index: 3),
                if (error != null) ...<Widget>[
                  const SizedBox(height: 16),
                  Text(error!,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: UstanomiTokens.accentCoral)),
                ],
              ]),
        ),
      ),
    );
  }
}

/// Fields of one sticker; pops the [StorySticker] or null.
class StickerEditorDialog extends StatefulWidget {
  const StickerEditorDialog({super.key, required this.type});
  final StickerType type;

  @override
  State<StickerEditorDialog> createState() => _StickerEditorDialogState();
}

class _StickerEditorDialogState extends State<StickerEditorDialog> {
  late final TextEditingController _text = TextEditingController(
      text: widget.type == StickerType.question ? 'Bana bir soru sor' : '');
  final TextEditingController _a = TextEditingController(text: 'Evet');
  final TextEditingController _b = TextEditingController(text: 'Hayır');
  String _color = kStickerColors.first;

  @override
  void dispose() {
    _text.dispose();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  bool get _valid =>
      _text.text.trim().isNotEmpty &&
      (widget.type != StickerType.poll ||
          (_a.text.trim().isNotEmpty && _b.text.trim().isNotEmpty));

  @override
  Widget build(BuildContext context) {
    final StickerType t = widget.type;
    return AlertDialog(
      title: Text(switch (t) {
        StickerType.text => 'Metin',
        StickerType.poll => 'Anket',
        StickerType.question => 'Soru',
      }),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          TextField(
            controller: _text,
            autofocus: true,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: t == StickerType.poll ? 'Soru' : 'Metin'),
          ),
          if (t == StickerType.poll) ...<Widget>[
            TextField(
              controller: _a,
              maxLength: 25,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: '1. seçenek'),
            ),
            TextField(
              controller: _b,
              maxLength: 25,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: '2. seçenek'),
            ),
          ],
          if (t == StickerType.text)
            Wrap(spacing: 8, children: <Widget>[
              for (final String c in kStickerColors)
                Semantics(
                  button: true,
                  selected: c == _color,
                  label: 'Renk $c',
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: () => setState(() => _color = c),
                    radius: 22,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: stickerColor(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: c == _color
                                ? UstanomiTokens.accentAmber
                                : Colors.white24,
                            width: c == _color ? 3 : 1),
                      ),
                    ),
                  ),
                ),
            ]),
        ]),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Vazgeç')),
        FilledButton(
          onPressed: !_valid
              ? null
              : () => Navigator.of(context).pop(StorySticker(
                    type: t,
                    text: _text.text.trim(),
                    options: t == StickerType.poll
                        ? <String>[_a.text.trim(), _b.text.trim()]
                        : const <String>[],
                    color: _color,
                  )),
          child: const Text('Ekle'),
        ),
      ],
    );
  }
}

/// Random retry key for one publish (UUID v4 layout).
String newStoryRequestId() {
  final Random r = Random.secure();
  final List<String> h = <String>[
    for (int i = 0; i < 16; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0')
  ];
  final String s = h.join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-'
      '${s.substring(16, 20)}-${s.substring(20)}';
}
