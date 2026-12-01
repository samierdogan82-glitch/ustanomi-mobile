import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'review_models.dart';

/// Five tappable stars; [onChanged] gets 1..5.
class StarPicker extends StatelessWidget {
  const StarPicker(
      {super.key,
      required this.value,
      required this.onChanged,
      this.size = 36});
  final int value;
  final ValueChanged<int> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
      for (int i = 1; i <= kReviewStarsMax; i++)
        IconButton(
          tooltip: '$i yıldız',
          iconSize: size,
          onPressed: () {
            HapticFeedback.selectionClick();
            onChanged(i);
          },
          icon: Icon(
              i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
              color: i <= value
                  ? UstanomiTokens.accentAmber
                  : UstanomiTokens.textMuted),
        ),
    ]);
  }
}

/// Read-only stars for review tiles.
class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.stars, this.size = 14});
  final int stars;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$stars yıldız',
        child: ExcludeSemantics(
          child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
            for (int i = 1; i <= kReviewStarsMax; i++)
              Icon(i <= stars ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: size, color: UstanomiTokens.accentAmber),
          ]),
        ),
      );
}

const List<String> _starHints = <String>[
  '',
  'Çok kötü',
  'Kötü',
  'İdare eder',
  'İyi',
  'Mükemmel',
];

/// Asks the customer to rate the pro after releasing the escrow. Opens on
/// the root navigator; returns null when skipped.
Future<ReviewDraft?> showReviewSheet(BuildContext context,
    {required String jobTitle, String? proName, ReviewDraft? initial}) {
  return showModalBottomSheet<ReviewDraft>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext ctx) =>
        ReviewSheet(jobTitle: jobTitle, proName: proName, initial: initial),
  );
}

class ReviewSheet extends StatefulWidget {
  const ReviewSheet(
      {super.key, required this.jobTitle, this.proName, this.initial});
  final String jobTitle;
  final String? proName;

  /// Editing an existing review: its stars and text to start from.
  final ReviewDraft? initial;

  @override
  State<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<ReviewSheet> {
  late int _stars = widget.initial?.stars ?? 0;
  late final TextEditingController _comment =
      TextEditingController(text: widget.initial?.comment ?? '');

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _submit() {
    final String text = _comment.text.trim();
    final Map<String, String> errors =
        validateReviewDraft(stars: _stars, comment: text);
    if (errors.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errors.values.first)));
      return;
    }
    Navigator.of(context)
        .pop(ReviewDraft(stars: _stars, comment: text.isEmpty ? null : text));
  }

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + bottom),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
                widget.initial == null
                    ? 'Uzmanı değerlendir'
                    : 'Değerlendirmeni düzenle',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
                widget.proName == null || widget.proName!.isEmpty
                    ? '${widget.jobTitle} işi nasıl geçti?'
                    : '${widget.proName} ile ${widget.jobTitle} işi nasıl geçti?',
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            const SizedBox(height: 8),
            StarPicker(
                value: _stars,
                onChanged: (int v) => setState(() => _stars = v)),
            SizedBox(
              height: 20,
              child: Text(_starHints[_stars],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: UstanomiTokens.accentAmber,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              maxLength: kReviewCommentMaxChars,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Yorumun (isteğe bağlı)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: _stars == 0 ? null : _submit,
                child: const Text('Gönder')),
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Şimdi değil')),
          ]),
    );
  }
}
