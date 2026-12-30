import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'stories_models.dart';

/// "#FFB020" -> Color.
Color stickerColor(String hex) =>
    Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

/// A story sticker at its height on the story. Taps on it never reach the
/// story behind (no skipping to the next story while voting).
///
/// [isMine]: the viewer owns the story (sees poll totals and answers).
/// Callbacks are null in the editor preview (read-only).
class StickerOverlay extends StatelessWidget {
  const StickerOverlay({
    super.key,
    required this.sticker,
    this.poll,
    this.isMine = false,
    this.answerCount = 0,
    this.onVote,
    this.onAnswer,
    this.onShowAnswers,
  });

  final StorySticker sticker;
  final StoryPoll? poll;
  final bool isMine;
  final int answerCount;
  final void Function(int option)? onVote;
  final VoidCallback? onAnswer;
  final VoidCallback? onShowAnswers;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment(0, sticker.y * 2 - 1),
      child: GestureDetector(
        // Swallow taps: they belong to the sticker, not to story navigation.
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: switch (sticker.type) {
              StickerType.text => _TextSticker(sticker: sticker),
              StickerType.poll => _PollSticker(
                  sticker: sticker,
                  poll: poll ?? const StoryPoll(),
                  showResults: isMine || (poll?.myVote != null),
                  onVote: isMine ? null : onVote),
              StickerType.question => _QuestionSticker(
                  sticker: sticker,
                  isMine: isMine,
                  answerCount: answerCount,
                  onAnswer: onAnswer,
                  onShowAnswers: onShowAnswers),
            },
          ),
        ),
      ),
    );
  }
}

class _TextSticker extends StatelessWidget {
  const _TextSticker({required this.sticker});
  final StorySticker sticker;

  @override
  Widget build(BuildContext context) {
    final Color c = stickerColor(sticker.color);
    // Dark text gets a light pill; light text a dark one.
    final bool dark = c.computeLuminance() < 0.3;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? Colors.white : Colors.black54,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(sticker.text,
            textAlign: TextAlign.center,
            style:
                TextStyle(color: c, fontSize: 24, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const <BoxShadow>[
            BoxShadow(blurRadius: 12, color: Colors.black38)
          ],
        ),
        child: Padding(padding: const EdgeInsets.all(12), child: child),
      );
}

class _PollSticker extends StatelessWidget {
  const _PollSticker({
    required this.sticker,
    required this.poll,
    required this.showResults,
    this.onVote,
  });
  final StorySticker sticker;
  final StoryPoll poll;
  final bool showResults;
  final void Function(int option)? onVote;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Text(sticker.text,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.black,
                fontSize: 17,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (int i = 0; i < sticker.options.length && i < 2; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: showResults
                ? _ResultBar(
                    label: sticker.options[i],
                    percent: poll.percent(i),
                    mine: poll.myVote == i)
                : Semantics(
                    container: true,
                    button: true,
                    label: 'Oy ver: ${sticker.options[i]}',
                    excludeSemantics: true,
                    child: OutlinedButton(
                      onPressed: onVote == null ? null : () => onVote!(i),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(40),
                        foregroundColor: Colors.black,
                        side: const BorderSide(color: Colors.black26),
                      ),
                      child: Text(sticker.options[i],
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
          ),
        if (showResults)
          Text('${poll.total} oy',
              style: const TextStyle(color: Colors.black54, fontSize: 12)),
      ]),
    );
  }
}

class _ResultBar extends StatelessWidget {
  const _ResultBar(
      {required this.label, required this.percent, required this.mine});
  final String label;
  final int percent;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label yüzde $percent',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 40,
          // Full width: the filled part is a fraction of this, not the size.
          width: double.infinity,
          child: Stack(children: <Widget>[
            const Positioned.fill(child: ColoredBox(color: Color(0xFFEDEDED))),
            FractionallySizedBox(
              widthFactor: percent / 100,
              heightFactor: 1,
              child: ColoredBox(
                  color: mine
                      ? UstanomiTokens.accentAmber
                      : const Color(0xFFCFCFCF)),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: <Widget>[
                  Expanded(
                      child: Text(label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w700))),
                  Text('%$percent',
                      style: const TextStyle(
                          color: Colors.black, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _QuestionSticker extends StatelessWidget {
  const _QuestionSticker({
    required this.sticker,
    required this.isMine,
    required this.answerCount,
    this.onAnswer,
    this.onShowAnswers,
  });
  final StorySticker sticker;
  final bool isMine;
  final int answerCount;
  final VoidCallback? onAnswer;
  final VoidCallback? onShowAnswers;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Text(sticker.text,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.black,
                fontSize: 17,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        if (isMine)
          FilledButton(
            onPressed: onShowAnswers,
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(40),
                backgroundColor: UstanomiTokens.accentAmber,
                foregroundColor: Colors.black),
            child: Text('Yanıtlar ($answerCount)'),
          )
        else
          Semantics(
            container: true,
            button: true,
            label: 'Soruyu yanıtla',
            excludeSemantics: true,
            child: InkWell(
              onTap: onAnswer,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 40,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDEDED),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text('Yanıtını yaz…',
                    style: TextStyle(color: Colors.black54)),
              ),
            ),
          ),
      ]),
    );
  }
}
