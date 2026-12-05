import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Motion tokens. Everything honours the OS "reduce motion" setting
/// (MediaQuery.disableAnimations): durations collapse to zero.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 360);

  /// Gap between items in a staggered entrance; capped so long lists don't drag.
  static const Duration stagger = Duration(milliseconds: 40);
  static const int staggerCap = 10;

  // [enter] also drives opacity and counters, so it never overshoots; the
  // soft bounce lives in [spring] (press feedback).
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve spring = Curves.easeOutBack;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// Scales its child down slightly while pressed and springs back — tactile
/// feedback without stealing taps from the child (uses a Listener).
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.scale = 0.97});
  final Widget child;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Motion.of(context, _down ? Motion.fast : Motion.slow),
        curve: _down ? Curves.easeOut : Motion.spring,
        child: widget.child,
      ),
    );
  }
}

/// Fades and slides its child up when first shown; [index] staggers lists.
class EntranceAnimation extends StatefulWidget {
  const EntranceAnimation({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = 24,
  });

  final Widget child;
  final int index;
  final double offset;

  @override
  State<EntranceAnimation> createState() => _EntranceAnimationState();
}

class _EntranceAnimationState extends State<EntranceAnimation>
    with SingleTickerProviderStateMixin {
  // The stagger delay is part of the curve (Interval), not a Timer: a frame
  // is always scheduled, so tests settle deterministically and late items
  // never get stuck before their delay fires.
  late final int _slot = widget.index.clamp(0, Motion.staggerCap);
  late final Duration _total = Motion.slow + Motion.stagger * _slot;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: _total);
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(
        (Motion.stagger * _slot).inMilliseconds / _total.inMilliseconds, 1,
        curve: Motion.enter),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (BuildContext context, Widget? child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _t.value) * widget.offset),
          child: child,
        ),
      ),
    );
  }
}

/// Loading placeholder with a moving sheen (replaces bare spinners in lists).
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    super.key,
    this.width,
    this.height = 16,
    this.radius = UstanomiTokens.radiusSm,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, _) {
        final double x = _c.value * 3 - 1; // sweep -1 .. 2
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(x - 1, 0),
              end: Alignment(x, 0),
              colors: <Color>[
                context.colors.bgSurface,
                context.colors.bgElevated,
                context.colors.bgSurface,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A list of card-shaped shimmer rows for loading states. Sizes itself to
/// its rows, so it also works inside another scroll view (home feed).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 5, this.itemHeight = 84});
  final int count;
  final double itemHeight;

  @override
  Widget build(BuildContext context) {
    final List<Widget> rows = <Widget>[
      for (int i = 0; i < count; i++) ...<Widget>[
        if (i > 0) const SizedBox(height: UstanomiTokens.space3),
        ShimmerBox(height: itemHeight, radius: UstanomiTokens.radiusMd),
      ],
    ];
    return Semantics(
      label: 'Yükleniyor',
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) => c.hasBoundedHeight
            // Filling a screen or tab: clips instead of overflowing.
            ? ListView(
                padding: const EdgeInsets.all(UstanomiTokens.space4),
                physics: const NeverScrollableScrollPhysics(),
                children: rows)
            // Inside another scroll view: takes its natural height.
            : Padding(
                padding: const EdgeInsets.all(UstanomiTokens.space4),
                child: Column(children: rows)),
      ),
    );
  }
}

/// Number that counts to its new value instead of jumping.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.value,
    this.style,
    this.format,
  });

  final int value;
  final TextStyle? style;
  final String Function(int)? format;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.enter,
      builder: (BuildContext context, double v, _) {
        final int n = v.round();
        return Text(format?.call(n) ?? '$n', style: style);
      },
    );
  }
}

/// Container with the brand gradient (primary call-to-action surfaces).
class GradientPill extends StatelessWidget {
  const GradientPill({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: UstanomiTokens.brandGradient,
          borderRadius: BorderRadius.circular(999),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: context.colors.accentCoral.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: UstanomiTokens.space6, vertical: 14),
              child: DefaultTextStyle.merge(
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15),
                child: IconTheme.merge(
                  data: const IconThemeData(color: Colors.white, size: 18),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
