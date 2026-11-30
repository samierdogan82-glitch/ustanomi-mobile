import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../moderation/report_sheet.dart';
import '../social/social_models.dart' show relativeTimeTr;
import 'review_models.dart';
import 'review_sheet.dart';
import 'reviews_repository.dart';

/// "Yorumlar" on a pro profile: visible reviews with the pro's reply. The
/// pro answers from their own profile; others can report a review.
class ReviewsSection extends ConsumerWidget {
  const ReviewsSection({super.key, required this.proUserId});
  final int proUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<ProReviews> data =
        ref.watch(proReviewsProvider(proUserId));
    final AuthState auth = ref.watch(authControllerProvider);
    final bool isOwner = auth.isLoggedIn && auth.user?.id == proUserId;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              const Text('Yorumlar',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              if (data.value case final ProReviews r when r.ratingCount > 0)
                Text('${r.ratingCount}',
                    style: const TextStyle(color: UstanomiTokens.textMuted)),
            ]),
            const SizedBox(height: 8),
            switch (data) {
              AsyncData<ProReviews>(value: final ProReviews r)
                  when r.reviews.isEmpty =>
                const Text('Henüz yorum yok.',
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              AsyncData<ProReviews>(value: final ProReviews r) => Column(
                  children: <Widget>[
                    for (final JobReview review in r.reviews)
                      ReviewTile(
                          review: review,
                          canReply: isOwner && !review.hasReply,
                          canReport:
                              auth.isLoggedIn && !isOwner && !review.mine,
                          onReplied: () =>
                              ref.invalidate(proReviewsProvider(proUserId))),
                  ],
                ),
              AsyncError<ProReviews>() => const Text('Yorumlar yüklenemedi.',
                  style: TextStyle(color: UstanomiTokens.textMuted)),
              _ => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator())),
            },
          ]),
    );
  }
}

class ReviewTile extends ConsumerWidget {
  const ReviewTile({
    super.key,
    required this.review,
    this.canReply = false,
    this.canReport = false,
    this.onReplied,
  });

  final JobReview review;
  final bool canReply;
  final bool canReport;
  final VoidCallback? onReplied;

  Future<void> _reply(BuildContext context, WidgetRef ref) async {
    final String? text = await showReplyDialog(context);
    if (text == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reviewsRepositoryProvider).reply(review.id, text);
      messenger
          .showSnackBar(const SnackBar(content: Text('Yanıtın yayınlandı.')));
      onReplied?.call();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: UstanomiTokens.accentCoral));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(children: <Widget>[
                Expanded(
                  child: Text(review.reviewerName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                StarRow(stars: review.stars),
                const SizedBox(width: 8),
                Text(relativeTimeTr(review.createdAt),
                    style: const TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 12)),
                if (canReport)
                  IconButton(
                    tooltip: 'Yorumu şikâyet et',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.flag_outlined, size: 18),
                    onPressed: () => showReportSheet(context,
                        targetType: 'JOB_REVIEW', targetId: '${review.id}'),
                  ),
              ]),
              if (review.comment != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(review.comment!),
              ],
              if (review.hasReply) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: UstanomiTokens.accentAmber.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Uzmanın yanıtı',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: UstanomiTokens.accentAmber)),
                        const SizedBox(height: 2),
                        Text(review.reply!),
                      ]),
                ),
              ],
              if (canReply)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _reply(context, ref),
                    icon: const Icon(Icons.reply, size: 18),
                    label: const Text('Yanıtla'),
                  ),
                ),
            ]),
      ),
    );
  }
}

/// The pro's one-time answer; opens on the root navigator.
Future<String?> showReplyDialog(BuildContext context) => showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (BuildContext ctx) => const _ReplyDialog(),
    );

class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog();

  @override
  State<_ReplyDialog> createState() => _ReplyDialogState();
}

class _ReplyDialogState extends State<_ReplyDialog> {
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Yoruma yanıt ver'),
        content: TextField(
          controller: _c,
          autofocus: true,
          maxLength: kReviewCommentMaxChars,
          maxLines: 4,
          minLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              hintText: 'Yanıtın herkese görünür, tek seferlik.',
              counterText: ''),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () {
                final String t = _c.text.trim();
                if (t.isEmpty) return;
                Navigator.of(context).pop(t);
              },
              child: const Text('Yayınla')),
        ],
      );
}
