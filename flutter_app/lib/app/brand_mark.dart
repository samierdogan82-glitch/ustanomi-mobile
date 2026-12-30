import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Approved Ustanomi brand mark (`Ustanomi_Marka/ustanomi-simge-aday.svg`):
/// gold speech bubble (`#F6B21C`) with two white dots and a white checkmark
/// on dark espresso (`#1C1710`).
class UstanomiMarkPainter extends CustomPainter {
  const UstanomiMarkPainter({
    this.color = const Color(0xFFF6B21C),
    this.detailColor = Colors.white,
    this.cutout = false,
  });

  /// Bubble fill colour (`#F6B21C` for brand, `Colors.white` for monochrome).
  final Color color;

  /// Dots and checkmark colour (ignored when [cutout] is true).
  final Color detailColor;

  /// Punches transparent holes for Android monochrome themed icons.
  final bool cutout;

  static Path _bubblePath() => Path()
    ..moveTo(50, 32)
    ..lineTo(150, 32)
    ..arcToPoint(const Offset(178, 60), radius: const Radius.circular(28))
    ..lineTo(178, 114)
    ..arcToPoint(const Offset(150, 142), radius: const Radius.circular(28))
    ..lineTo(96, 142)
    ..lineTo(60, 174)
    ..lineTo(60, 142)
    ..lineTo(50, 142)
    ..arcToPoint(const Offset(22, 114), radius: const Radius.circular(28))
    ..lineTo(22, 60)
    ..arcToPoint(const Offset(50, 32), radius: const Radius.circular(28))
    ..close();

  static Path _checkPath() => Path()
    ..moveTo(100, 86)
    ..lineTo(119, 107)
    ..lineTo(157, 58);

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final double k = s / 1024;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    // Exact geometry from ustanomi-simge-aday.svg:
    // translate(512 520) scale(4.2) translate(-99 -103) in 1024x1024 space.
    canvas.translate(512 * k, 520 * k);
    canvas.scale(4.2 * k);
    canvas.translate(-99, -103);

    final Path bubble = _bubblePath();
    if (cutout) {
      canvas.saveLayer(const Rect.fromLTWH(0, 0, 200, 200), Paint());
      canvas.drawPath(bubble, Paint()..color = color);
      final Paint clearFill = Paint()..blendMode = BlendMode.clear;
      canvas.drawCircle(const Offset(42, 90), 8.5, clearFill);
      canvas.drawCircle(const Offset(70, 88), 14, clearFill);
      canvas.drawPath(
        _checkPath(),
        Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    } else {
      canvas.drawPath(bubble, Paint()..color = color);
      final Paint dotPaint = Paint()..color = detailColor;
      canvas.drawCircle(const Offset(42, 90), 8.5, dotPaint);
      canvas.drawCircle(const Offset(70, 88), 14, dotPaint);
      canvas.drawPath(
        _checkPath(),
        Paint()
          ..color = detailColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(UstanomiMarkPainter old) =>
      old.color != color ||
      old.detailColor != detailColor ||
      old.cutout != cutout;
}

/// Approved speech-bubble brand mark (`ustanomi-simge-aday.svg`).
/// [tile] renders the `#1C1710` rounded square behind it.
class UstanomiMark extends StatelessWidget {
  const UstanomiMark({
    super.key,
    required this.size,
    this.tile = false,
    this.color = const Color(0xFFF6B21C),
    this.scale = 1,
    this.cutout = false,
  });

  final double size;
  final bool tile;
  final Color color;

  /// Shrinks the mark inside its box (adaptive foreground uses ~0.88).
  final double scale;
  final bool cutout;

  static const Color tileBackground = Color(0xFF1C1710);

  @override
  Widget build(BuildContext context) {
    final bool useCutout = cutout || color == Colors.white;
    final Widget mark = CustomPaint(
      size: Size.square(size * scale),
      painter: UstanomiMarkPainter(
        color: color,
        cutout: useCutout,
      ),
    );
    if (!tile) {
      return SizedBox.square(dimension: size, child: Center(child: mark));
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tileBackground,
        borderRadius: BorderRadius.circular(size * 224 / 1024),
      ),
      child: mark,
    );
  }
}

/// Official `ustanomi` wordmark from `Ustanomi_Marka/ustanomi-logo*.svg`.
class UstanomiWordmark extends StatelessWidget {
  const UstanomiWordmark({
    super.key,
    this.height = 28,
    this.lightBackground,
  });

  final double height;
  final bool? lightBackground;

  @override
  Widget build(BuildContext context) {
    final bool isLight =
        lightBackground ?? Theme.of(context).brightness == Brightness.light;
    final String asset = isLight
        ? 'assets/brand/ustanomi-logo.svg'
        : 'assets/brand/ustanomi-logo-acik.svg';
    return SvgPicture.asset(
      asset,
      height: height,
      semanticsLabel: 'ustanomi',
    );
  }
}
