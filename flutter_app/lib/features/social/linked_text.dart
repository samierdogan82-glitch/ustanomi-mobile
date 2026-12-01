import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Route of the hashtag page: `/tag/<tag>` (tag without '#').
const String kTagPath = '/tag';

/// One piece of a caption / comment: plain text, `#tag` or `@handle`.
sealed class TextPart {
  const TextPart(this.text);

  /// Exactly as written (with '#' / '@').
  final String text;
}

class PlainPart extends TextPart {
  const PlainPart(super.text);
}

class TagPart extends TextPart {
  const TagPart(super.text, this.tag);

  /// Normalized like the server's normalize_hashtag (Turkish lowercase).
  final String tag;
}

class MentionPart extends TextPart {
  const MentionPart(super.text, this.handle);

  /// Without '@'.
  final String handle;
}

// Same rules as includes/social.php extract_hashtags / extract_mentions;
// demo handles may contain '.', so mentions allow it (trailing '.' dropped).
final RegExp _token = RegExp(
  r'(?<![\p{L}\p{N}_&])#([\p{L}\p{N}_]{2,50})|(?<![\p{L}\p{N}_.])@([A-Za-z0-9_.]{2,64})',
  unicode: true,
);

/// "#İzmir" -> "izmir": Turkish-aware lowercase (İ->i, I->ı).
String normalizeHashtag(String raw) =>
    raw.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// Splits [text] into plain runs, hashtags and mentions.
List<TextPart> parseLinkedText(String text) {
  final List<TextPart> out = <TextPart>[];
  int at = 0;
  for (final RegExpMatch m in _token.allMatches(text)) {
    String raw = m.group(0)!;
    int end = m.end;
    final String? tag = m.group(1);
    String? handle = m.group(2);
    if (handle != null) {
      // "@ali." at a sentence end: the dot is punctuation.
      while (handle!.endsWith('.')) {
        handle = handle.substring(0, handle.length - 1);
        raw = raw.substring(0, raw.length - 1);
        end--;
      }
      if (handle.length < 2) continue;
    }
    if (m.start > at) out.add(PlainPart(text.substring(at, m.start)));
    out.add(tag != null
        ? TagPart(raw, normalizeHashtag(tag))
        : MentionPart(raw, handle!.toLowerCase()));
    at = end;
  }
  if (at < text.length) out.add(PlainPart(text.substring(at)));
  return out;
}

/// Text whose #tags open the hashtag page and @handles the pro profile.
class LinkedText extends StatefulWidget {
  const LinkedText(
    this.text, {
    super.key,
    this.style,
    this.linkStyle,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final String text;
  final TextStyle? style;

  /// For tags and mentions; defaults to [style] in bold.
  final TextStyle? linkStyle;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final List<TapGestureRecognizer> _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final TapGestureRecognizer t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final TapGestureRecognizer t = TapGestureRecognizer()..onTap = onTap;
    _taps.add(t);
    return t;
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final TextStyle link = widget.linkStyle ??
        (widget.style ?? const TextStyle())
            .copyWith(fontWeight: FontWeight.w800);
    return Text.rich(
      TextSpan(children: <InlineSpan>[
        for (final TextPart p in parseLinkedText(widget.text))
          switch (p) {
            PlainPart() => TextSpan(text: p.text),
            TagPart(:final String tag) => TextSpan(
                text: p.text,
                style: link,
                recognizer: _tap(() =>
                    context.push('$kTagPath/${Uri.encodeComponent(tag)}')),
              ),
            MentionPart(:final String handle) => TextSpan(
                text: p.text,
                style: link,
                recognizer: _tap(() => context.push('/pro/$handle')),
              ),
          },
      ]),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
