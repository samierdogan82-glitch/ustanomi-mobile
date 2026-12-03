import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'review_models.dart';

const String kReviewsPath = String.fromEnvironment('USTANOMI_REVIEWS_PATH',
    defaultValue: '/api/reviews.php');

abstract interface class ReviewsRepository {
  /// Visible reviews of a pro, newest first, with rating_avg / rating_count.
  Future<ProReviews> forPro(int proUserId);

  /// Reviews the signed-in user wrote (one per job).
  Future<List<JobReview>> mine();

  /// Customer of a released job rates the pro once. [proUserId] lets the demo
  /// attribute the review; the server takes it from the job.
  Future<JobReview> create(
      {required int jobId,
      required int proUserId,
      required int stars,
      String? comment});

  /// The reviewed pro answers once.
  Future<JobReview> reply(int reviewId, String reply);

  /// The reviewer changes stars / text (server: within 30 days).
  Future<JobReview> update(int reviewId, {required int stars, String? comment});

  /// The reviewer removes their review; the pro's rating is recomputed.
  Future<void> delete(int reviewId);
}

JobReview _review(Object? r) {
  final Object? m = r is Map ? r['review'] : r;
  if (m is! Map) throw ApiException('Değerlendirme kaydedilemedi.');
  return JobReview.fromJson(m.cast<String, Object?>());
}

List<JobReview> _reviews(Object? list) => list is List
    ? list
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> m) =>
            JobReview.fromJson(m.cast<String, Object?>()))
        .toList(growable: false)
    : const <JobReview>[];

class ApiReviewsRepository implements ReviewsRepository {
  ApiReviewsRepository(this._api);
  final ApiClient _api;

  @override
  Future<ProReviews> forPro(int proUserId) async {
    final Object? r = await _api
        .get(kReviewsPath, query: <String, Object?>{'proUserId': proUserId});
    if (r is! Map) return ProReviews.empty;
    return ProReviews(
      proUserId: int.tryParse('${r['proUserId'] ?? proUserId}') ?? proUserId,
      ratingAvg: double.tryParse('${r['ratingAvg'] ?? 0}') ?? 0,
      ratingCount: int.tryParse('${r['ratingCount'] ?? 0}') ?? 0,
      reviews: _reviews(r['reviews']),
    );
  }

  @override
  Future<List<JobReview>> mine() async {
    final Object? r =
        await _api.get(kReviewsPath, query: <String, Object?>{'mine': '1'});
    return _reviews(r is Map ? r['reviews'] : null);
  }

  @override
  Future<JobReview> create(
          {required int jobId,
          required int proUserId,
          required int stars,
          String? comment}) async =>
      _review(await _api.post(kReviewsPath, <String, Object?>{
        'action': 'create',
        'jobId': jobId,
        'stars': stars,
        if ((comment ?? '').trim().isNotEmpty) 'comment': comment!.trim(),
      }));

  @override
  Future<JobReview> update(int reviewId,
          {required int stars, String? comment}) async =>
      _review(await _api.post(kReviewsPath, <String, Object?>{
        'action': 'update',
        'reviewId': reviewId,
        'stars': stars,
        'comment': comment,
      }));

  @override
  Future<void> delete(int reviewId) => _api.post(kReviewsPath,
      <String, Object?>{'action': 'delete', 'reviewId': reviewId});

  @override
  Future<JobReview> reply(int reviewId, String reply) async =>
      _review(await _api.post(kReviewsPath, <String, Object?>{
        'action': 'reply',
        'reviewId': reviewId,
        'reply': reply.trim(),
      }));
}

/// In-memory reviews over the seeded demo pros. The demo customer (id 1)
/// writes, the demo pro (id 2) answers.
class DemoReviewsRepository implements ReviewsRepository {
  DemoReviewsRepository({this.viewerUserId = 1, this.viewerName = 'Siz'});

  final int viewerUserId;
  final String viewerName;
  final List<JobReview> _reviews = List<JobReview>.of(demoReviewSeed);
  int _nextId = 100;

  @override
  Future<ProReviews> forPro(int proUserId) async {
    final ({double avg, int count}) s = demoReviewStats(proUserId, _reviews);
    final List<JobReview> own = _reviews
        .where((JobReview r) => r.proUserId == proUserId)
        .toList(growable: false)
      ..sort((JobReview a, JobReview b) => b.createdAt.compareTo(a.createdAt));
    return ProReviews(
        proUserId: proUserId,
        ratingAvg: s.avg,
        ratingCount: s.count,
        reviews: own);
  }

  @override
  Future<List<JobReview>> mine() async =>
      _reviews.where((JobReview r) => r.mine).toList(growable: false);

  @override
  Future<JobReview> create(
      {required int jobId,
      required int proUserId,
      required int stars,
      String? comment}) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final Map<String, String> errors =
        validateReviewDraft(stars: stars, comment: comment);
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first, statusCode: 400);
    }
    if (_reviews.any((JobReview r) => r.jobId == jobId)) {
      throw ApiException('Bu işi zaten değerlendirdiniz.', statusCode: 403);
    }
    final String text = (comment ?? '').trim();
    final JobReview r = JobReview(
      id: _nextId++,
      jobId: jobId,
      reviewerUserId: viewerUserId,
      proUserId: proUserId,
      reviewerName: viewerName,
      stars: stars,
      comment: text.isEmpty ? null : text,
      createdAt: DateTime.now(),
      mine: true,
    );
    _reviews.add(r);
    return r;
  }

  @override
  Future<JobReview> update(int reviewId,
      {required int stars, String? comment}) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final Map<String, String> errors =
        validateReviewDraft(stars: stars, comment: comment);
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first, statusCode: 400);
    }
    final int i =
        _reviews.indexWhere((JobReview r) => r.id == reviewId && r.mine);
    if (i < 0) throw ApiException('Değerlendirme bulunamadı.', statusCode: 404);
    final JobReview old = _reviews[i];
    final String text = (comment ?? '').trim();
    return _reviews[i] = JobReview(
      id: old.id,
      jobId: old.jobId,
      reviewerUserId: old.reviewerUserId,
      proUserId: old.proUserId,
      reviewerName: old.reviewerName,
      stars: stars,
      comment: text.isEmpty ? null : text,
      reply: old.reply,
      repliedAt: old.repliedAt,
      createdAt: old.createdAt,
      mine: true,
    );
  }

  @override
  Future<void> delete(int reviewId) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final int before = _reviews.length;
    _reviews.removeWhere((JobReview r) => r.id == reviewId && r.mine);
    if (_reviews.length == before) {
      throw ApiException('Değerlendirme bulunamadı.', statusCode: 404);
    }
  }

  @override
  Future<JobReview> reply(int reviewId, String reply) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final String text = reply.trim();
    if (text.isEmpty) throw ApiException('Yanıt boş olamaz.', statusCode: 400);
    if (text.length > kReviewCommentMaxChars) {
      throw ApiException(
          'Yanıt en fazla $kReviewCommentMaxChars karakter olabilir.',
          statusCode: 400);
    }
    final int i = _reviews.indexWhere((JobReview r) => r.id == reviewId);
    if (i < 0) {
      throw ApiException('Değerlendirme bulunamadı.', statusCode: 404);
    }
    if (_reviews[i].hasReply) {
      throw ApiException('Bu değerlendirmeyi zaten yanıtladınız.',
          statusCode: 409);
    }
    return _reviews[i] = _reviews[i].withReply(text);
  }
}

final Provider<ReviewsRepository> reviewsRepositoryProvider =
    Provider<ReviewsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiReviewsRepository(api) : DemoReviewsRepository();
});

/// A pro's reviews for the profile page; refreshed after a reply.
final proReviewsProvider = FutureProvider.autoDispose.family<ProReviews, int>(
    (Ref ref, int proUserId) =>
        ref.watch(reviewsRepositoryProvider).forPro(proUserId));

/// Reviews the signed-in customer wrote, by job id; drives the
/// "Değerlendirmen" chip on the jobs list.
class MyReviewsController extends AsyncNotifier<Map<int, JobReview>> {
  @override
  Future<Map<int, JobReview>> build() async {
    final List<JobReview> list =
        await ref.watch(reviewsRepositoryProvider).mine();
    return <int, JobReview>{for (final JobReview r in list) r.jobId: r};
  }

  /// Sends the draft and shows the review at once; rethrows so the caller
  /// can report the server's message.
  Future<JobReview> submit(
      {required int jobId,
      required int proUserId,
      required ReviewDraft draft}) async {
    final JobReview r = await ref.read(reviewsRepositoryProvider).create(
        jobId: jobId,
        proUserId: proUserId,
        stars: draft.stars,
        comment: draft.comment);
    state = AsyncData<Map<int, JobReview>>(<int, JobReview>{
      ...state.value ?? const <int, JobReview>{},
      jobId: r,
    });
    return r;
  }

  /// Changes an existing review in place.
  Future<JobReview> edit(JobReview old, ReviewDraft draft) async {
    final JobReview r = await ref
        .read(reviewsRepositoryProvider)
        .update(old.id, stars: draft.stars, comment: draft.comment);
    state = AsyncData<Map<int, JobReview>>(<int, JobReview>{
      ...state.value ?? const <int, JobReview>{},
      old.jobId: r,
    });
    return r;
  }

  /// Removes a review.
  Future<void> remove(JobReview old) async {
    await ref.read(reviewsRepositoryProvider).delete(old.id);
    final Map<int, JobReview> next =
        Map<int, JobReview>.of(state.value ?? const <int, JobReview>{})
          ..remove(old.jobId);
    state = AsyncData<Map<int, JobReview>>(next);
  }
}

final AsyncNotifierProvider<MyReviewsController, Map<int, JobReview>>
    myReviewsProvider =
    AsyncNotifierProvider<MyReviewsController, Map<int, JobReview>>(
        MyReviewsController.new);
