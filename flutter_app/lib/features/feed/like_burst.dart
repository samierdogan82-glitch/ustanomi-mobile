import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Double-tap like: a big heart pops, a ring expands and small hearts fly
/// outwards. Driven by an external controller (0 -> 1) so the page can replay it.
class LikeBurst extends StatelessWidget {
  const LikeBurst({super.key, required this.animation, this.size = 110});

  final Animation<double> animation;
  final double size;

  static const int particles = 8;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (BuildContext context, _) {
          final double t = animation.value;
          if (t == 0 || t == 1) return const SizedBox.shrink();
          // Heart: elastic pop in the first half, fade out at the end.
          final double pop =
              Curves.elasticOut.transform((t / 0.55).clamp(0, 1));
          final double fade =
              1 - Curves.easeIn.transform(((t - 0.6) / 0.4).clamp(0, 1));
          // Ring and particles: expand over the first 70 %.
          final double spread =
              Curves.easeOutCubic.transform((t / 0.7).clamp(0, 1));
          final double particleFade = 1 - ((t - 0.35) / 0.4).clamp(0.0, 1.0);
          return SizedBox(
            width: size * 2.4,
            height: size * 2.4,
            child: Stack(alignment: Alignment.center, children: <Widget>[
              Opacity(
                opacity: (1 - spread) * 0.8,
                child: Container(
                  width: size * (0.6 + spread * 1.4),
                  height: size * (0.6 + spread * 1.4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: UstanomiTokens.accentCoral,
                        width: 3 * (1 - spread) + 0.5),
                  ),
                ),
              ),
              for (int i = 0; i < particles; i++)
                Transform.translate(
                  offset: Offset.fromDirection(
                      i * 2 * math.pi / particles - math.pi / 2,
                      spread * size * 0.95),
                  child: Opacity(
                    opacity: particleFade,
                    child: Icon(Icons.favorite,
                        size: size * 0.18,
                        color: i.isEven
                            ? UstanomiTokens.accentCoral
                            : UstanomiTokens.accentAmber),
                  ),
                ),
              Opacity(
                opacity: fade,
                child: Transform.scale(
                  scale: pop,
                  child: Icon(Icons.favorite,
                      size: size,
                      color: UstanomiTokens.accentCoral,
                      shadows: const <Shadow>[
                        Shadow(color: Color(0x88000000), blurRadius: 18)
                      ]),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Small elastic "pop" when [trigger] changes (e.g. like toggled) — but not
/// on first build, so swiping to a new video does not make every icon jump.
class PopOnChange extends StatefulWidget {
  const PopOnChange({super.key, required this.trigger, required this.child});
  final Object trigger;
  final Widget child;

  @override
  State<PopOnChange> createState() => _PopOnChangeState();
}

class _PopOnChangeState extends State<PopOnChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520), value: 1);
  late final Animation<double> _scale = Tween<double>(begin: 0.6, end: 1)
      .animate(CurvedAnimation(parent: _c, curve: Curves.elasticOut));

  @override
  void didUpdateWidget(covariant PopOnChange old) {
    super.didUpdateWidget(old);
    final bool reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (old.trigger != widget.trigger && !reduce) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}
