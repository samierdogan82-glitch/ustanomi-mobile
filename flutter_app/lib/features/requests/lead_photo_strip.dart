import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'lead_models.dart';
import '../../core/network/media_auth.dart';

/// Picks up to [remaining] gallery photos for a lead; overridable in tests.
typedef LeadPhotoPicker = Future<List<String>> Function(int remaining);

final Provider<LeadPhotoPicker> leadPhotoPickerProvider =
    Provider<LeadPhotoPicker>((Ref ref) {
  return (int remaining) async {
    if (remaining <= 0) return const <String>[];
    final ImagePicker picker = ImagePicker();
    if (remaining == 1) {
      final XFile? f = await picker.pickImage(
          source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      return f == null ? const <String>[] : <String>[f.path];
    }
    final List<XFile> files = await picker.pickMultiImage(
        maxWidth: 1600, imageQuality: 85, limit: remaining);
    return files.take(remaining).map((XFile f) => f.path).toList();
  };
});

/// Horizontal thumbnails of a lead's photos (URLs or local paths). With
/// [onAdd] an add tile follows them while fewer than [Lead.maxPhotos] are
/// present; with [onRemove] each thumbnail gets an X.
class LeadPhotoStrip extends StatelessWidget {
  const LeadPhotoStrip({
    super.key,
    required this.photos,
    this.onAdd,
    this.onRemove,
    this.size = 84,
  });

  final List<String> photos;
  final VoidCallback? onAdd;
  final void Function(int index)? onRemove;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bool canAdd = onAdd != null && photos.length < Lead.maxPhotos;
    if (photos.isEmpty && !canAdd) return const SizedBox.shrink();
    return SizedBox(
      height: size,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (int i = 0; i < photos.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(children: <Widget>[
                Semantics(
                  image: true,
                  label: 'Talep fotoğrafı ${i + 1}',
                  child: LeadPhotoThumb(url: photos[i], size: size),
                ),
                if (onRemove != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Semantics(
                      button: true,
                      label: 'Fotoğrafı kaldır',
                      child: InkWell(
                        onTap: () => onRemove!(i),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                              color: context.colors.bgPrimary,
                              shape: BoxShape.circle),
                          child: const Icon(Icons.close, size: 14),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          if (canAdd)
            Semantics(
              button: true,
              label: 'Fotoğraf ekle',
              child: InkWell(
                onTap: onAdd,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: size,
                  decoration: BoxDecoration(
                    border: Border.all(color: context.colors.borderSubtle),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.add_a_photo_outlined,
                      color: context.colors.textMuted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One square thumbnail: network URL, existing local file, or a placeholder.
class LeadPhotoThumb extends StatelessWidget {
  const LeadPhotoThumb({super.key, required this.url, this.size = 84});
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => ColoredBox(
          color: context.colors.bgElevated,
          child: Icon(Icons.image_outlined, color: context.colors.textMuted),
        );
    Widget img;
    if (url.startsWith('assets/')) {
      img = Image.asset(url,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder());
    } else if (url.startsWith('http')) {
      img = Image.network(url,
          headers: MediaAuth.headersFor(url),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder());
    } else if (!kIsWeb && url.isNotEmpty && File(url).existsSync()) {
      img = Image.file(File(url),
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder());
    } else {
      img = placeholder();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(dimension: size, child: img),
    );
  }
}
