import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/profession_picker.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../feed/feed_models.dart';
import '../feed/poster_image.dart';
import 'upload_repository.dart';

const String kPhotoUploadRoute = '/upload/photo';

/// Opens the gallery for up to [max] photos; their paths in pick order.
/// Overridable in tests.
final Provider<Future<List<String>> Function(int max)> photoPickerProvider =
    Provider<Future<List<String>> Function(int max)>((Ref ref) {
  return (int max) async {
    if (max <= 0) return const <String>[];
    final List<XFile> picked = await ImagePicker().pickMultiImage(
        limit: max < 2 ? 2 : max, maxWidth: 2048, imageQuality: 90);
    return <String>[for (final XFile f in picked.take(max)) f.path];
  };
});

/// Photo post (carousel): 1-10 photos, the first is the cover.
class PhotoUploadScreen extends ConsumerStatefulWidget {
  const PhotoUploadScreen({super.key, this.onPublished});
  final void Function(FeedVideo post)? onPublished;

  @override
  ConsumerState<PhotoUploadScreen> createState() => _PhotoUploadScreenState();
}

class _PhotoUploadScreenState extends ConsumerState<PhotoUploadScreen> {
  final List<String> _photos = <String>[];
  final TextEditingController _title = TextEditingController();
  final TextEditingController _desc = TextEditingController();
  final TextEditingController _price = TextEditingController();
  String _category = '';
  Map<String, String> _errors = const <String, String>{};
  String? _error;
  double? _progress;

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    try {
      final List<String> more =
          await ref.read(photoPickerProvider)(kMaxPhotos - _photos.length);
      if (more.isEmpty || !mounted) return;
      setState(() {
        _photos.addAll(more.take(kMaxPhotos - _photos.length));
        _errors = Map<String, String>.of(_errors)..remove('photos');
        _error = null;
      });
    } on PlatformException {
      if (mounted) {
        setState(() =>
            _error = 'Fotoğraflara erişim izni verilmedi. Ayarlar’dan izin '
                'verebilirsiniz.');
      }
    }
  }

  /// One key per screen visit: retries of the same publish stay one post.
  late final String _requestId =
      'p${DateTime.now().microsecondsSinceEpoch}${identityHashCode(this)}';

  PhotoUploadDraft get _draft => PhotoUploadDraft(
        clientRequestId: _requestId,
        photoPaths: List<String>.of(_photos),
        title: _title.text,
        category: _category,
        description: _desc.text,
        startingPriceKurus: (int.tryParse(_price.text) ?? 0) * 100,
      );

  Future<void> _publish() async {
    if (_progress != null) return;
    final PhotoUploadDraft d = _draft;
    final Map<String, String> errors = d.validate();
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _progress = 0);
    try {
      final FeedVideo post =
          await ref.read(uploadRepositoryProvider).uploadPhotos(
        d,
        onProgress: (double p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      ref.read(myUploadsProvider.notifier).add(post);
      HapticFeedback.mediumImpact();
      if (mounted) widget.onPublished?.call(post);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) =>
      DarkSurface(child: Builder(builder: _dark));

  Widget _dark(BuildContext context) {
    final bool busy = _progress != null;
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: UstanomiTokens.bgPrimary,
        title: const Text('Fotoğraf paylaş'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: <Widget>[
            SizedBox(
              height: 150,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: <Widget>[
                  for (int i = 0; i < _photos.length; i++)
                    _Thumb(
                      path: _photos[i],
                      cover: i == 0,
                      onRemove: busy
                          ? null
                          : () => setState(() => _photos.removeAt(i)),
                    ),
                  if (_photos.length < kMaxPhotos)
                    _AddTile(
                      empty: _photos.isEmpty,
                      onTap: busy ? null : _add,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _photos.isEmpty
                  ? 'En fazla $kMaxPhotos fotoğraf. İlki kapak olur.'
                  : '${_photos.length}/$kMaxPhotos fotoğraf · ilki kapak',
              style: const TextStyle(
                  color: UstanomiTokens.textMuted, fontSize: 12),
            ),
            if (_errors['photos'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_errors['photos']!,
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
                hintText: 'Örn. Mutfak tadilatı önce / sonra',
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
                hintText: '#etiket ve @kullanıcı ekleyebilirsin',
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
            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(_error!,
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
              FilledButton(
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
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.path, required this.cover, this.onRemove});
  final String path;
  final bool cover;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 100,
          child: Stack(fit: StackFit.expand, children: <Widget>[
            PosterImage(
                url: path,
                fallback: const ColoredBox(
                    color: UstanomiTokens.bgElevated,
                    child: Icon(Icons.image_outlined))),
            if (cover)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(
                  color: Colors.black54,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 2),
                    child: Text('Kapak',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: 'Fotoğrafı çıkar',
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: const Icon(Icons.cancel,
                    color: Colors.white,
                    shadows: <Shadow>[Shadow(blurRadius: 6)]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.empty, this.onTap});
  final bool empty;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: empty ? 'Fotoğraf seç' : 'Fotoğraf ekle',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: empty ? 200 : 100,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: UstanomiTokens.accentAmber),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.add_photo_alternate_outlined,
                  color: UstanomiTokens.accentAmber, size: 32),
              const SizedBox(height: 4),
              Text(empty ? 'Fotoğraf seç' : 'Ekle',
                  style: const TextStyle(color: UstanomiTokens.accentAmber)),
            ],
          ),
        ),
      ),
    );
  }
}
