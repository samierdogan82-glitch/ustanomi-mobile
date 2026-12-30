import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/nav.dart';
import '../../app/profession_picker.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/feed_models.dart';
import '../feed/poster_image.dart';
import 'clip_edit_screen.dart';
import 'drafts.dart';
import 'recorder_screen.dart';
import 'upload_repository.dart';

/// A video chosen from camera or gallery, with what we know about it.
class PickedVideo {
  const PickedVideo(
      {required this.path,
      required this.sizeBytes,
      this.duration = Duration.zero,
      this.posterPath});
  final String path;
  final int sizeBytes;
  final Duration duration;

  /// JPEG frame made on the device; shown in grids and sent with the upload.
  final String? posterPath;
}

/// Makes a cover frame for a picked video; null when the platform cannot
/// (web) or the file is unreadable. Overridable in tests.
final Provider<Future<String?> Function(String videoPath)>
    posterGeneratorProvider =
    Provider<Future<String?> Function(String videoPath)>((Ref ref) {
  return (String videoPath) => _thumbnail(videoPath, 500);
});

/// A JPEG of the frame at [ms] (the chosen cover). Overridable in tests.
final Provider<Future<String?> Function(String videoPath, int ms)>
    coverFrameProvider =
    Provider<Future<String?> Function(String videoPath, int ms)>(
        (Ref ref) => _thumbnail);

Future<String?> _thumbnail(String videoPath, int ms) async {
  if (kIsWeb) return null;
  try {
    return await VideoThumbnail.thumbnailFile(
      video: videoPath,
      imageFormat: ImageFormat.JPEG,
      maxWidth: 720,
      quality: 80,
      timeMs: ms,
    ).timeout(const Duration(seconds: 8), onTimeout: () => null);
  } on Object catch (e) {
    debugPrint('poster generation failed: ${e.runtimeType}');
    return null;
  }
}

/// Opens the system camera / gallery. Overridable in tests.
final Provider<Future<PickedVideo?> Function(ImageSource)> videoPickerProvider =
    Provider<Future<PickedVideo?> Function(ImageSource)>((Ref ref) {
  return (ImageSource source) async {
    final XFile? f = await ImagePicker()
        .pickVideo(source: source, maxDuration: kMaxVideoDuration);
    if (f == null) return null;
    return PickedVideo(path: f.path, sizeBytes: await f.length());
  };
});

class UploadScreen extends ConsumerStatefulWidget {
  const UploadScreen(
      {super.key,
      this.onPublished,
      this.showPreview = true,
      this.draft,
      this.onDraftSaved});

  final void Function(FeedVideo video)? onPublished;

  /// Opens with this draft's video and form filled in.
  final VideoDraft? draft;

  /// Called after "Taslak olarak kaydet".
  final VoidCallback? onDraftSaved;

  /// Off in widget tests (no native video player there).
  final bool showPreview;

  @override
  ConsumerState<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends ConsumerState<UploadScreen> {
  PickedVideo? _video;
  VideoPlayerController? _preview;
  String? _pickError;

  @override
  void dispose() {
    _preview?.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    setState(() => _pickError = null);
    PickedVideo? v;
    try {
      // "Kamerayla çek" opens the in-app recorder (flip, torch, countdown);
      // its own "Yükle" button still reaches the gallery.
      v = source == ImageSource.camera
          ? await Navigator.of(context, rootNavigator: true).push<PickedVideo>(
              MaterialPageRoute<PickedVideo>(
                  fullscreenDialog: true,
                  builder: (_) => const RecorderScreen()))
          : await ref.read(videoPickerProvider)(source);
    } on PlatformException catch (e) {
      setState(() => _pickError =
          e.code == 'camera_access_denied' || e.code == 'photo_access_denied'
              ? 'Erişim izni verilmedi. Ayarlar’dan izin verebilirsiniz.'
              : 'Video açılamadı.');
      return;
    }
    if (v == null || !mounted) return;

    final String? poster = await ref.read(posterGeneratorProvider)(v.path);
    if (!mounted) return;
    await _attach(PickedVideo(
        path: v.path,
        sizeBytes: v.sizeBytes,
        duration: v.duration,
        posterPath: poster));
  }

  @override
  void initState() {
    super.initState();
    final VideoDraft? d = widget.draft;
    if (d != null) {
      _video = d.picked;
      Future<void>.microtask(() => _attach(d.picked));
    }
  }

  /// Shows [v]: starts the muted looping preview (when enabled) and reads the
  /// real duration from it.
  Future<void> _attach(PickedVideo picked) async {
    PickedVideo v = picked;
    _preview?.dispose();
    _preview = null;
    if (widget.showPreview) {
      final VideoPlayerController c = VideoPlayerController.file(File(v.path));
      try {
        await c.initialize();
        await c.setLooping(true);
        await c.setVolume(0);
        await c.play();
        _preview = c;
        v = PickedVideo(
            path: v.path,
            sizeBytes: v.sizeBytes,
            duration: c.value.duration,
            posterPath: v.posterPath);
      } on Object {
        await c.dispose();
      }
    }
    if (mounted) setState(() => _video = v);
  }

  void _reset() {
    _preview?.dispose();
    setState(() {
      _preview = null;
      _video = null;
    });
  }

  @override
  Widget build(BuildContext context) =>
      DarkSurface(child: Builder(builder: _dark));

  Widget _dark(BuildContext context) {
    final PickedVideo? v = _video;
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: UstanomiTokens.bgPrimary,
        title: const Text('İşini paylaş'),
        actions: <Widget>[
          if (v != null)
            TextButton(onPressed: _reset, child: const Text('Değiştir')),
        ],
      ),
      body: SafeArea(
        child: v == null
            ? _SourcePicker(onPick: _pick, error: _pickError)
            : UploadDetailsForm(
                video: v,
                preview: _preview,
                onPublished: widget.onPublished,
                draft: widget.draft,
                onDraftSaved: widget.onDraftSaved,
              ),
      ),
    );
  }
}

class _SourcePicker extends StatelessWidget {
  const _SourcePicker({required this.onPick, this.error});
  final void Function(ImageSource) onPick;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Icon(Icons.videocam_outlined,
                    size: 64, color: UstanomiTokens.accentAmber),
                const SizedBox(height: 12),
                const Text('Yaptığın işi göster, müşteri gelsin.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                    'En fazla ${kMaxVideoDuration.inSeconds} saniye, dikey çekim önerilir.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: UstanomiTokens.textMuted)),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => onPick(ImageSource.camera),
                  icon: const Icon(Icons.fiber_manual_record),
                  label: const Text('Kamerayla çek'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: UstanomiTokens.accentCoral,
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => onPick(ImageSource.gallery),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('Galeriden seç'),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                ),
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

/// Title, category, price and publish with progress.
class UploadDetailsForm extends ConsumerStatefulWidget {
  const UploadDetailsForm(
      {super.key,
      required this.video,
      this.preview,
      this.onPublished,
      this.draft,
      this.onDraftSaved});

  /// Prefills the form; publishing deletes it, saving updates it.
  final VideoDraft? draft;
  final VoidCallback? onDraftSaved;

  final PickedVideo video;
  final VideoPlayerController? preview;
  final void Function(FeedVideo video)? onPublished;

  @override
  ConsumerState<UploadDetailsForm> createState() => _UploadDetailsFormState();
}

class _UploadDetailsFormState extends ConsumerState<UploadDetailsForm> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _desc = TextEditingController();
  final TextEditingController _price = TextEditingController();
  String _category = '';
  Map<String, String> _errors = const <String, String>{};
  String? _submitError;
  double? _progress; // null = idle

  /// Trim / cover from the clip editor, and the cover image it made.
  ClipEdit? _edit;
  String? _coverPath;
  bool _savingDraft = false;

  @override
  void initState() {
    super.initState();
    final VideoDraft? d = widget.draft;
    if (d != null) {
      _title.text = d.title;
      _desc.text = d.description;
      if (d.priceKurus > 0) _price.text = '${d.priceKurus ~/ 100}';
      _category = d.category;
      _edit = d.edit;
    }
  }

  Future<void> _saveDraft() async {
    if (_savingDraft || _progress != null) return;
    setState(() => _savingDraft = true);
    final VideoUploadDraft f = _draft;
    try {
      await ref.read(draftsProvider.notifier).save(VideoDraft(
            id: widget.draft?.id ?? newDraftId(),
            videoPath: f.filePath,
            posterPath: f.posterPath,
            title: f.title.trim(),
            category: f.category,
            description: f.description.trim(),
            priceKurus: f.startingPriceKurus,
            duration: f.duration,
            sizeBytes: f.sizeBytes,
            edit: f.edit,
            savedAt: DateTime.now(),
          ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Taslak kaydedildi. Profilinde "Taslaklar"da.')));
      widget.onDraftSaved?.call();
    } on Object {
      if (mounted) {
        setState(() => _submitError = 'Taslak kaydedilemedi, tekrar deneyin.');
      }
    } finally {
      if (mounted) setState(() => _savingDraft = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _price.dispose();
    super.dispose();
  }

  VideoUploadDraft get _draft => VideoUploadDraft(
        filePath: widget.video.path,
        title: _title.text,
        category: _category,
        description: _desc.text,
        startingPriceKurus: (int.tryParse(_price.text) ?? 0) * 100,
        duration: widget.video.duration,
        sizeBytes: widget.video.sizeBytes,
        posterPath: _coverPath ?? widget.video.posterPath,
        edit: _edit,
      );

  Future<void> _editClip() async {
    final ClipEditResult? r = await Navigator.of(context, rootNavigator: true)
        .push<ClipEditResult>(MaterialPageRoute<ClipEditResult>(
      builder: (_) => ClipEditScreen(
          video: widget.video,
          initial: _edit,
          showPreview: widget.preview != null),
    ));
    if (r == null || !mounted) return;
    setState(() {
      _edit = r.edit;
      _coverPath = r.posterPath ?? _coverPath;
      _errors = Map<String, String>.of(_errors)..remove('video');
    });
  }

  Future<void> _publish() async {
    if (_progress != null) return;
    final VideoUploadDraft draft = _draft;
    final Map<String, String> errors = draft.validate();
    setState(() {
      _errors = errors;
      _submitError = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _progress = 0);
    try {
      final FeedVideo v = await ref.read(uploadRepositoryProvider).upload(
        draft,
        onProgress: (double p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      ref.read(myUploadsProvider.notifier).add(v);
      // A published draft is done.
      final String? draftId = widget.draft?.id;
      if (draftId != null) {
        await ref.read(draftsProvider.notifier).delete(draftId);
      }
      HapticFeedback.mediumImpact();
      if (mounted) widget.onPublished?.call(v);
    } on ApiException catch (e) {
      if (mounted) setState(() => _submitError = e.message);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final VideoPlayerController? p = widget.preview;
    final bool busy = _progress != null;
    final double mb = widget.video.sizeBytes / (1024 * 1024);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: <Widget>[
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 180,
              height: 320,
              color: Colors.black,
              child: p != null && p.value.isInitialized
                  ? FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(
                          width: p.value.size.width,
                          height: p.value.size.height,
                          child: VideoPlayer(p)),
                    )
                  : PosterImage(
                      url: widget.video.posterPath,
                      fallback: const Icon(Icons.movie_outlined,
                          size: 48, color: Colors.white38)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${widget.video.duration.inSeconds > 0 ? '${widget.video.duration.inSeconds} sn · ' : ''}'
          '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB',
          textAlign: TextAlign.center,
          style: const TextStyle(color: UstanomiTokens.textMuted, fontSize: 12),
        ),
        if (_edit != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Kırpıldı: ${formatClipTime(_edit!.start)} – '
              '${formatClipTime(_edit!.end)} (${_edit!.length.inSeconds} sn)',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: UstanomiTokens.accentAmber, fontSize: 12),
            ),
          ),
        if (widget.video.duration > Duration.zero)
          Center(
            child: TextButton.icon(
              onPressed: busy ? null : _editClip,
              icon: const Icon(Icons.content_cut, size: 18),
              label: const Text('Kırp ve kapak seç'),
            ),
          ),
        if (_errors['video'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_errors['video']!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: UstanomiTokens.accentCoral)),
          ),
        const SizedBox(height: 20),
        TextField(
          controller: _title,
          enabled: !busy,
          maxLength: 180,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Başlık',
            hintText: 'Örn. Banyo seramiği 1 günde',
            errorText: _errors['title'],
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 4),
        ProfessionPicker(
          value: _category,
          enabled: !busy,
          onChanged: (String c) => setState(() => _category = c),
        ),
        if (_errors['category'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_errors['category']!,
                style: const TextStyle(
                    color: UstanomiTokens.accentCoral, fontSize: 12)),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _desc,
          enabled: !busy,
          minLines: 2,
          maxLines: 5,
          maxLength: 1500,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Açıklama (isteğe bağlı)',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _price,
          enabled: !busy,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          decoration: const InputDecoration(
            labelText: 'Başlangıç fiyatı (isteğe bağlı)',
            suffixText: '₺',
            border: OutlineInputBorder(),
          ),
        ),
        if (_submitError != null) ...<Widget>[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(_submitError!,
                style: const TextStyle(color: UstanomiTokens.accentCoral)),
          ),
        ],
        const SizedBox(height: 20),
        if (busy) ...<Widget>[
          LinearProgressIndicator(
              value: _progress,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3)),
          const SizedBox(height: 8),
          Text('Yükleniyor… %${((_progress ?? 0) * 100).round()}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: UstanomiTokens.textMuted)),
        ] else
          Row(children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _savingDraft ? null : _saveDraft,
                icon: const Icon(Icons.drafts_outlined),
                label: const Text('Taslak'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _publish,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: UstanomiTokens.accentAmber,
                  foregroundColor: UstanomiTokens.bgPrimary,
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Paylaş'),
              ),
            ),
          ]),
      ],
    );
  }
}
