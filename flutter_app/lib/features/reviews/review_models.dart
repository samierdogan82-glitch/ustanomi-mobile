import '../messages/messages_models.dart' show parseServerTime;

/// Stars a review may carry (`job_reviews.stars TINYINT 1-5`).
const int kReviewStarsMin = 1;
const int kReviewStarsMax = 5;

/// `job_reviews.comment` / `reply` are VARCHAR(1000).
const int kReviewCommentMaxChars = 1000;

/// One job review (`api/reviews.php` row).
class JobReview {
  const JobReview({
    required this.id,
    required this.jobId,
    required this.reviewerUserId,
    required this.proUserId,
    required this.reviewerName,
    required this.stars,
    required this.createdAt,
    this.comment,
    this.reply,
    this.repliedAt,
    this.mine = false,
  });

  final int id;
  final int jobId;
  final int reviewerUserId;
  final int proUserId;

  /// Masked ("Ahmet Y.") unless the viewer is the reviewer or the pro.
  final String reviewerName;
  final int stars;
  final String? comment;
  final String? reply;
  final DateTime? repliedAt;
  final DateTime createdAt;
  final bool mine;

  bool get hasReply => (reply ?? '').isNotEmpty;

  factory JobReview.fromJson(Map<String, Object?> j) {
    int n(String k) => int.tryParse('${j[k] ?? 0}') ?? 0;
    String? text(String k) {
      final Object? v = j[k];
      if (v == null) return null;
      final String s = '$v';
      return s.isEmpty ? null : s;
    }

    return JobReview(
      id: n('id'),
      jobId: n('jobId'),
      reviewerUserId: n('reviewerUserId'),
      proUserId: n('proUserId'),
      reviewerName: '${j['reviewerName'] ?? 'Müşteri'}',
      stars: n('stars').clamp(0, kReviewStarsMax),
      comment: text('comment'),
      reply: text('reply'),
      repliedAt:
          j['repliedAt'] == null ? null : parseServerTime(j['repliedAt']),
      createdAt: parseServerTime(j['createdAt']),
      mine: j['mine'] == true,
    );
  }

  JobReview withReply(String reply, {DateTime? at}) => JobReview(
        id: id,
        jobId: jobId,
        reviewerUserId: reviewerUserId,
        proUserId: proUserId,
        reviewerName: reviewerName,
        stars: stars,
        comment: comment,
        reply: reply,
        repliedAt: at ?? DateTime.now(),
        createdAt: createdAt,
        mine: mine,
      );
}

/// What the customer picked in the review sheet before it is sent.
class ReviewDraft {
  const ReviewDraft({required this.stars, this.comment});
  final int stars;
  final String? comment;
}

/// A pro's visible reviews with the stored aggregate.
class ProReviews {
  const ProReviews({
    required this.proUserId,
    required this.ratingAvg,
    required this.ratingCount,
    required this.reviews,
  });

  final int proUserId;
  final double ratingAvg;
  final int ratingCount;
  final List<JobReview> reviews;

  static const ProReviews empty = ProReviews(
      proUserId: 0, ratingAvg: 0, ratingCount: 0, reviews: <JobReview>[]);
}

/// Client-side copy of `validate_review_payload()`; field -> Turkish message.
Map<String, String> validateReviewDraft(
        {required int stars, String? comment}) =>
    <String, String>{
      if (stars < kReviewStarsMin || stars > kReviewStarsMax)
        'stars': 'Lütfen 1 ile 5 arasında bir puan verin.',
      if ((comment ?? '').trim().length > kReviewCommentMaxChars)
        'comment': 'Yorum en fazla $kReviewCommentMaxChars karakter olabilir.',
    };

/// "4,9" style average for headers and tiles.
String formatRating(double avg) =>
    avg.toStringAsFixed(1).replaceFirst('.', ',');

/// Seeded reviews for the demo pros (user ids 1..4 follow `demoFeed`).
final List<JobReview> demoReviewSeed = <JobReview>[
  JobReview(
      id: 1,
      jobId: 101,
      reviewerUserId: 7,
      proUserId: 1,
      reviewerName: 'Zeynep K.',
      stars: 5,
      comment: 'Pano işini aynı gün bitirdi, çok temiz çalıştı.',
      reply: 'Teşekkürler, tekrar bekleriz.',
      repliedAt: DateTime.now().subtract(const Duration(days: 2)),
      createdAt: DateTime.now().subtract(const Duration(days: 3))),
  JobReview(
      id: 2,
      jobId: 102,
      reviewerUserId: 8,
      proUserId: 1,
      reviewerName: 'Murat A.',
      stars: 4,
      comment: 'Fiyat/performans iyi, biraz geç geldi.',
      createdAt: DateTime.now().subtract(const Duration(days: 9))),
  JobReview(
      id: 3,
      jobId: 103,
      reviewerUserId: 9,
      proUserId: 2,
      reviewerName: 'Elif S.',
      stars: 5,
      comment: 'Salon boyası harika oldu.',
      createdAt: DateTime.now().subtract(const Duration(days: 1))),
  JobReview(
      id: 4,
      jobId: 104,
      reviewerUserId: 10,
      proUserId: 3,
      reviewerName: 'Can D.',
      stars: 4,
      comment: 'Kaçağı kırmadan buldu.',
      createdAt: DateTime.now().subtract(const Duration(days: 12))),
  JobReview(
      id: 5,
      jobId: 105,
      reviewerUserId: 11,
      proUserId: 4,
      reviewerName: 'Selin Y.',
      stars: 5,
      createdAt: DateTime.now().subtract(const Duration(days: 20))),
  JobReview(
      id: 101,
      jobId: 1001,
      reviewerUserId: 21,
      proUserId: 101,
      reviewerName: 'Elif Kaya',
      stars: 5,
      comment: 'Zamanında geldi, temiz çalıştı.',
      createdAt: DateTime.now().subtract(const Duration(days: 1))),
  JobReview(
      id: 102,
      jobId: 1002,
      reviewerUserId: 22,
      proUserId: 101,
      reviewerName: 'Ayşe Demir',
      stars: 5,
      comment: 'Kapaklar artık sessiz kapanıyor.',
      createdAt: DateTime.now().subtract(const Duration(days: 3))),
  JobReview(
      id: 103,
      jobId: 1003,
      reviewerUserId: 23,
      proUserId: 101,
      reviewerName: 'Burak Kaya',
      stars: 4,
      comment: 'İş düzgün, biraz gecikme oldu.',
      createdAt: DateTime.now().subtract(const Duration(days: 6))),
];

/// Average and count of the seeded demo reviews for one pro.
({double avg, int count}) demoReviewStats(int proUserId,
    [List<JobReview>? reviews]) {
  final List<JobReview> own = (reviews ?? demoReviewSeed)
      .where((JobReview r) => r.proUserId == proUserId)
      .toList(growable: false);
  if (own.isEmpty) return (avg: 0, count: 0);
  final int sum = own.fold<int>(0, (int a, JobReview r) => a + r.stars);
  return (avg: sum / own.length, count: own.length);
}
