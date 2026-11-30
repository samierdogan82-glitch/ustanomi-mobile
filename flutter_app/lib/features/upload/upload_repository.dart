import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../feed/feed_models.dart';

/// Multipart endpoint for showcase videos (field `video` + metadata).
/// The repo's PHP backend has no video endpoint yet; set this once it exists.
const String kVideoUploadPath = String.fromEnvironment(
    'USTANOMI_VIDEO_UPLOAD_PATH',
    defaultValue: '/api/talent_video_upload.php');

const Duration kMaxVideoDuration = Duration(seconds: 60);
const int kMaxVideoBytes = 100 * 1024 * 1024; // 100 MB

/// Showcase category -> backend cluster code (`talent_feed.php`).
const Map<String, String> kShowcaseClusters = <String, String>{
  'Elektrik': 'HOME_TECH',
  'Tesisat': 'HOME_TECH',
  'Klima & Kombi': 'HOME_TECH',
  'Boya & Badana': 'RENOVATION',
  'Mobilya Montaj': 'RENOVATION',
  'Genel Tadilat': 'RENOVATION',
  'Temizlik': 'HOME_SERVICES',
  'Nakliyat': 'HOME_SERVICES',
};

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
  });

  final String filePath;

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
        if (duration > kMaxVideoDuration)
          'video':
              'Video en fazla ${kMaxVideoDuration.inSeconds} saniye olabilir.',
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
        'durationMs': duration.inMilliseconds,
      };
}

abstract interface class UploadRepository {
  Future<FeedVideo> upload(VideoUploadDraft draft,
      {void Function(double)? onProgress});
}

class ApiUploadRepository implements UploadRepository {
  ApiUploadRepository(this._api);
  final ApiClient _api;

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
