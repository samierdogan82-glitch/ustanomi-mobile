import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../feed/feed_models.dart';

/// Multipart endpoint for showcase videos (field `video` + metadata).
/// The repo's PHP backend has no video endpoint yet; set this once it exists.
const String kVideoUploadPath = String.fromEnvironment(
    'USTANOMI_VIDEO_UPLOAD_PATH',
    defaultValue: '/api/talent_video_upload.php');

const Duration kMaxVideoDuration = Duration(seconds: 60);
const int kMaxVideoBytes = 100 * 1024 * 1024; // 100 MB

/// Showcase category (profession) -> backend cluster code (`talent_feed.php`).
final Map<String, String> kShowcaseClusters = <String, String>{
  for (final ProfessionCluster c in kProfessionClusters)
    for (final String p in c.professions) p: c.code,
};

/// Shortest clip a trim may leave (server: USTANOMI_VIDEO_MIN_CLIP_MS).
const Duration kMinClipDuration = Duration(seconds: 1);

/// Trim range and cover frame chosen on the device, in the original video's
/// time. The server cuts the clip with ffmpeg (talent_video_upload.php).
class ClipEdit {
  const ClipEdit({required this.start, required this.end, this.coverAt});
  final Duration start;
  final Duration end;

  /// Frame used as the cover; null = the clip's first frame.
  final Duration? coverAt;

  Duration get length => end - start;

  /// Whether this actually cuts something off a video of length [full].
  bool trims(Duration full) => start > Duration.zero || end < full;
}

class VideoUploadDraft {
  const VideoUploadDraft({
    required this.filePath,
    required this.title,
    required this.category,
    required this.description,
    required this.startingPriceKurus,
    required this.duration,
    required this.sizeBytes,
    this.posterPath,
    this.edit,
  });

  final String filePath;

  /// Trim / cover chosen in the clip editor; null = whole video.
  final ClipEdit? edit;

  /// Length after the trim.
  Duration get clipDuration => edit?.length ?? duration;

  /// Cover image generated on the device (null when it could not be made).
  final String? posterPath;
  final String title;
  final String category;
  final String description;
  final int startingPriceKurus;
  final Duration duration;
  final int sizeBytes;

  Map<String, String> validate() => <String, String>{
        if (title.trim().length < 4) 'title': 'Başlık en az 4 karakter olmalı.',
        if (category.isEmpty) 'category': 'Bir kategori seçin.',
        if (clipDuration > kMaxVideoDuration)
          'video': 'Video en fazla ${kMaxVideoDuration.inSeconds} saniye '
              'olabilir. "Kırp ve kapak seç" ile kısaltabilirsin.',
        if (edit != null && edit!.length < kMinClipDuration)
          'video': 'Kırpılan video en az 1 saniye olmalı.',
        if (sizeBytes > kMaxVideoBytes)
          'video':
              'Video en fazla ${kMaxVideoBytes ~/ (1024 * 1024)} MB olabilir.',
        if (startingPriceKurus < 0) 'price': 'Fiyat negatif olamaz.',
      };

  Map<String, Object?> fields() => <String, Object?>{
        'action': 'share_talent',
        'skillTitle': title.trim(),
        'description': description.trim(),
        'clusterCode': kShowcaseClusters[category] ?? 'HOME_TECH',
        'category': category,
        'startingPriceTl': (startingPriceKurus / 100).toStringAsFixed(2),
        'durationMs': clipDuration.inMilliseconds,
        if (edit != null && edit!.trims(duration)) ...<String, Object?>{
          'trimStartMs': edit!.start.inMilliseconds,
          'trimEndMs': edit!.end.inMilliseconds,
        },
        if (edit?.coverAt != null) 'coverMs': edit!.coverAt!.inMilliseconds,
      };
}

/// Multipart endpoint for photo posts (fields `photos[0]`..`photos[9]`).
const String kPhotoUploadPath = String.fromEnvironment(
    'USTANOMI_PHOTO_UPLOAD_PATH',
    defaultValue: '/api/talent_photo_upload.php');
const int kMaxPhotos = 10;

/// A photo post (carousel) ready to send.
class PhotoUploadDraft {
  const PhotoUploadDraft({
    required this.photoPaths,
    required this.title,
    required this.category,
    required this.description,
    required this.startingPriceKurus,
    this.clientRequestId,
  });

  /// In the order they will appear.
  final List<String> photoPaths;
  final String title;
  final String category;
  final String description;
  final int startingPriceKurus;

  /// Retry key: the same draft sent twice (timeout, double tap) makes one
  /// post on the server (talent_photo_upload.php clientRequestId).
  final String? clientRequestId;

  Map<String, String> validate() => <String, String>{
        if (photoPaths.isEmpty) 'photos': 'En az bir fotoğraf seçin.',
        if (photoPaths.length > kMaxPhotos)
          'photos': 'En fazla $kMaxPhotos fotoğraf seçebilirsiniz.',
        if (title.trim().length < 4) 'title': 'Başlık en az 4 karakter olmalı.',
        if (category.isEmpty) 'category': 'Bir kategori seçin.',
        if (startingPriceKurus < 0) 'price': 'Fiyat negatif olamaz.',
      };

  Map<String, Object?> fields() => <String, Object?>{
        'skillTitle': title.trim(),
        'description': description.trim(),
        'clusterCode': kShowcaseClusters[category] ?? 'HOME_TECH',
        'startingPriceTl': (startingPriceKurus / 100).toStringAsFixed(2),
        if (clientRequestId != null) 'clientRequestId': clientRequestId,
      };

  /// `photos[0]` .. `photos[n-1]`: PHP reads them as one ordered list.
  Map<String, String> files() => <String, String>{
        for (int i = 0; i < photoPaths.length; i++) 'photos[$i]': photoPaths[i],
      };
}

abstract interface class UploadRepository {
  Future<FeedVideo> upload(VideoUploadDraft draft,
      {void Function(double)? onProgress});

  /// Publishes a photo post; returns it as the feed shows it.
  Future<FeedVideo> uploadPhotos(PhotoUploadDraft draft,
      {void Function(double)? onProgress});
}

FeedVideo _fromPhotoDraft(PhotoUploadDraft d, {required String id}) =>
    FeedVideo(
      id: id,
      videoUrl: '',
      photos: d.photoPaths,
      posterUrl: d.photoPaths.first,
      proName: 'Siz',
      handle: 'siz',
      category: d.category,
      caption:
          d.description.trim().isEmpty ? d.title.trim() : d.description.trim(),
      city: '',
      rating: 0,
      likesCount: 0,
      verifiedKyc: false,
      title: d.title.trim(),
      startingPriceKurus: d.startingPriceKurus,
    );

class ApiUploadRepository implements UploadRepository {
  ApiUploadRepository(this._api);
  final ApiClient _api;

  @override
  Future<FeedVideo> uploadPhotos(PhotoUploadDraft draft,
      {void Function(double)? onProgress}) async {
    final Map<String, String> files = draft.files();
    final Object? r = await _api.upload(
      kPhotoUploadPath,
      fileField: 'photos[0]',
      filePath: files['photos[0]']!,
      fields: draft.fields(),
      extraFiles: <String, String>{
        for (final MapEntry<String, String> e in files.entries)
          if (e.key != 'photos[0]') e.key: e.value,
      },
      onProgress: onProgress,
    );
    final Map<String, Object?> j =
        r is Map ? r.cast<String, Object?>() : <String, Object?>{};
    final Object? item = j['talent'];
    if (item is Map) return FeedVideo.fromJson(item.cast<String, Object?>());
    return _fromPhotoDraft(draft, id: '${j['id'] ?? ''}');
  }

  @override
  Future<FeedVideo> upload(VideoUploadDraft draft,
      {void Function(double)? onProgress}) async {
    final Object? r = await _api.upload(
      kVideoUploadPath,
      fileField: 'video',
      filePath: draft.filePath,
      fields: draft.fields(),
      extraFiles: <String, String>{
        if (draft.posterPath != null) 'poster': draft.posterPath!,
      },
      onProgress: onProgress,
    );
    final Map<String, Object?> j =
        r is Map ? r.cast<String, Object?>() : <String, Object?>{};
    final Object? item = j['talent'] ?? j['item'];
    if (item is Map) return FeedVideo.fromJson(item.cast<String, Object?>());
    // Minimal response ({id, video_url}): build the card from the draft.
    return _fromDraft(draft,
        id: '${j['id'] ?? ''}',
        url: '${j['video_url'] ?? j['videoUrl'] ?? draft.filePath}');
  }
}

/// Simulates progress and keeps the video on-device so it shows in the feed.
class DemoUploadRepository implements UploadRepository {
  DemoUploadRepository({this.step = const Duration(milliseconds: 120)});
  final Duration step;

  @override
  Future<FeedVideo> uploadPhotos(PhotoUploadDraft draft,
      {void Function(double)? onProgress}) async {
    for (int i = 1; i <= 5; i++) {
      await Future<void>.delayed(step);
      onProgress?.call(i / 5);
    }
    return _fromPhotoDraft(draft,
        id: 'local_${DateTime.now().microsecondsSinceEpoch}');
  }

  @override
  Future<FeedVideo> upload(VideoUploadDraft draft,
      {void Function(double)? onProgress}) async {
    for (int i = 1; i <= 10; i++) {
      await Future<void>.delayed(step);
      onProgress?.call(i / 10);
    }
    return _fromDraft(draft,
        id: 'local_${DateTime.now().microsecondsSinceEpoch}',
        url: draft.filePath);
  }
}

FeedVideo _fromDraft(VideoUploadDraft d,
        {required String id, required String url}) =>
    FeedVideo(
      id: id,
      videoUrl: url,
      proName: 'Siz',
      handle: 'siz',
      category: d.category,
      caption:
          d.description.trim().isEmpty ? d.title.trim() : d.description.trim(),
      city: '',
      rating: 0,
      likesCount: 0,
      verifiedKyc: false,
      posterUrl: d.posterPath,
      title: d.title.trim(),
      startingPriceKurus: d.startingPriceKurus,
    );

final Provider<UploadRepository> uploadRepositoryProvider =
    Provider<UploadRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiUploadRepository(api) : DemoUploadRepository();
});

/// Videos the user shared this session; shown at the top of the feed.
class MyUploads extends Notifier<List<FeedVideo>> {
  @override
  List<FeedVideo> build() => const <FeedVideo>[];
  void add(FeedVideo v) => state = <FeedVideo>[v, ...state];
}

final NotifierProvider<MyUploads, List<FeedVideo>> myUploadsProvider =
    NotifierProvider<MyUploads, List<FeedVideo>>(MyUploads.new);
