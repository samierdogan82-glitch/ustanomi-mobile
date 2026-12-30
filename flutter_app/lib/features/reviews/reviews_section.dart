import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../feed/poster_image.dart';
import '../moderation/report_sheet.dart';
import '../social/social_models.dart' show relativeTimeTr;
import 'review_models.dart';
import 'review_sheet.dart';
import 'reviews_repository.dart';

/// "Yorumlar" on a pro profile: visible reviews with the pro's reply. The
/// pro answers from their own profile; others can report a review.
class ReviewsSection extends ConsumerWidget {
  const ReviewsSection({
    super.key,
    required this.proUserId,
    this.showHeader = true,
    this.groupedCard = false,
  });
  final int proUserId;
  final bool showHeader;
  final bool groupedCard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<ProReviews> data =
        ref.watch(proReviewsProvider(proUserId));
    final AuthState auth = ref.watch(authControllerProvider);
    final bool isOwner = auth.isLoggedIn && auth.user?.id == proUserId;
    return Padding(
      padding: groupedCard
          ? const EdgeInsets.only(top: 6, bottom: 16)
          : const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (showHeader) ...<Widget>[
              Row(children: <Widget>[
                const Text('Yorumlar',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                if (data.value case final ProReviews r when r.ratingCount > 0)
                  Text('${r.ratingCount}',
                      style: TextStyle(color: context.colors.textMuted)),
              ]),
              const SizedBox(height: 8),
            ],
            switch (data) {
              AsyncData<ProReviews>(value: final ProReviews r)
                  when r.reviews.isEmpty =>
                Text('Henüz yorum yok.',
                    style: TextStyle(color: context.colors.textMuted)),
              AsyncData<ProReviews>(value: final ProReviews r)
                  when groupedCard =>
                Material(
                  color: context.colors.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: context.colors.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < r.reviews.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                              color: context.colors.borderSubtle),
                        _GroupedReviewRow(
                          review: r.reviews[i],
                          canReply: isOwner && !r.reviews[i].hasReply,
                          canReport: auth.isLoggedIn &&
                              !isOwner &&
                              !r.reviews[i].mine,
                          onReplied: () =>
                              ref.invalidate(proReviewsProvider(proUserId)),
                        ),
                      ],
                    ],
                  ),
                ),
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
              AsyncError<ProReviews>() => Text('Yorumlar yüklenemedi.',
                  style: TextStyle(color: context.colors.textMuted)),
              _ => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator())),
            },
          ]),
    );
  }
}

String? _demoReviewerAsset(String name) => switch (name) {
      'Elif Kaya' => 'assets/brand/ustanomi_sample_elif.png',
      'Ayşe Demir' => 'assets/brand/ustanomi_sample_ayse.png',
      'Burak Kaya' => 'assets/brand/ustanomi_hero_marangoz.png',
      _ => null,
    };

Future<void> _replyToReview(
    BuildContext context, WidgetRef ref, JobReview review, VoidCallback? onReplied) async {
  final String? text = await showReplyDialog(context, review: review);
  if (text == null || !context.mounted) return;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final Color errorColor = context.colors.accentCoral;
  try {
    await ref.read(reviewsRepositoryProvider).reply(review.id, text);
    messenger
        .showSnackBar(const SnackBar(content: Text('Yanıtın yayınlandı.')));
    onReplied?.call();
  } on ApiException catch (e) {
    messenger.showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: errorColor));
  }
}

class _GroupedReviewRow extends ConsumerWidget {
  const _GroupedReviewRow({
    required this.review,
    required this.canReply,
    required this.canReport,
    this.onReplied,
  });

  final JobReview review;
  final bool canReply;
  final bool canReport;
  final VoidCallback? onReplied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    return InkWell(
      onTap: canReply
          ? () => _replyToReview(context, ref, review, onReplied)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            CircleAvatar(
              radius: 20,
              backgroundColor: c.bgElevated,
              child: _ReviewerAvatar(
                name: review.reviewerName,
                size: 40,
                textColor: c.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${review.reviewerName}  ·  ${formatRating(review.stars.toDouble())}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  if (review.comment != null &&
                      review.comment!.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      review.comment!,
                      style: TextStyle(fontSize: 13, color: c.textMuted),
                    ),
                  ],
                  if (review.hasReply) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      'Uzmanın yanıtı: ${review.reply!}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.amberText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (canReply) ...<Widget>[
              const SizedBox(width: 6),
              Text('Yanıtla',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.amberText)),
              Icon(Icons.chevron_right_rounded, color: c.textMuted),
            ] else if (canReport)
              IconButton(
                tooltip: 'Yorumu şikâyet et',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.flag_outlined, size: 18),
                onPressed: () => showReportSheet(context,
                    targetType: 'JOB_REVIEW', targetId: '${review.id}'),
              ),
          ],
        ),
      ),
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
    final String? text = await showReplyDialog(context, review: review);
    if (text == null || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      await ref.read(reviewsRepositoryProvider).reply(review.id, text);
      messenger
          .showSnackBar(const SnackBar(content: Text('Yanıtın yayınlandı.')));
      onReplied?.call();
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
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
                    style: TextStyle(
                        color: context.colors.textMuted, fontSize: 12)),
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
                    color: context.colors.accentAmber.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Uzmanın yanıtı',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.colors.amberText)),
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

/// The pro's one-time answer (UST-150 Ekran 038); opens on the root navigator.
Future<String?> showReplyDialog(BuildContext context, {JobReview? review}) {
  final ThemeData rootTheme =
      Theme.of(Navigator.of(context, rootNavigator: true).context);
  final UstanomiColors c =
      rootTheme.extension<UstanomiColors>() ?? context.colors;
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext ctx) => Theme(
      data: rootTheme,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: _ReplyDialog(review: review),
      ),
    ),
  );
}

class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog({this.review});
  final JobReview? review;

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
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final JobReview? r = widget.review;
    final double vh = MediaQuery.sizeOf(context).height;
    final double kb = MediaQuery.viewInsetsOf(context).bottom;
    final double minBodyHeight =
        (vh * 0.445).clamp(0.0, (vh - kb - 72).clamp(0.0, double.infinity));

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minBodyHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Yoruma yanıt ver',
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary)),
                  const SizedBox(height: 6),
                  Text('Usta görünümü',
                      style: TextStyle(color: c.textMuted, fontSize: 13)),
                  if (r != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: c.bgElevated,
                          child: _ReviewerAvatar(
                            name: r.reviewerName,
                            size: 40,
                            textColor: c.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(r.reviewerName,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: c.textPrimary)),
                              if (r.comment != null &&
                                  r.comment!.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 2),
                                Text(r.comment!,
                                    style: TextStyle(
                                        fontSize: 13, color: c.textMuted)),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: c.borderSubtle),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Icon(Icons.create_outlined,
                            size: 18, color: c.amberText),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _c,
                          autofocus: true,
                          maxLength: kReviewCommentMaxChars,
                          maxLines: 3,
                          minLines: 1,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 6),
                            labelText: 'Herkese açık yanıtın',
                            hintText: 'Yanıtın herkese görünür, tek seferlik.',
                            counterText: '',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    FilledButton(
                      key: const Key('review-reply-submit'),
                      onPressed: () {
                        final String t = _c.text.trim();
                        if (t.isEmpty) return;
                        Navigator.of(context).pop(t);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      child: const Text('Yanıtı paylaş'),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      key: const Key('review-reply-cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Vazgeç'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewerAvatar extends StatelessWidget {
  const _ReviewerAvatar({
    required this.name,
    required this.size,
    required this.textColor,
  });

  final String name;
  final double size;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final Widget fallback = Center(
      child: Text(
        name.isEmpty ? '?' : name.characters.first,
        style: TextStyle(fontWeight: FontWeight.w700, color: textColor),
      ),
    );
    final String? asset = _demoReviewerAsset(name);
    if (asset == null) return fallback;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: PosterImage(
          url: asset,
          alignment: Alignment.topCenter,
          fallback: fallback,
        ),
      ),
    );
  }
}
