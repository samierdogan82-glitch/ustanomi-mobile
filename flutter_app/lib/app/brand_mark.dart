import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The Ustanomi mark: a house whose body is a play button ("Yuva Play").
///
/// One amber silhouette on navy. Read one way it is a home with a lit doorway,
/// read the other way it is a play button — so homeowners, renters and people
/// scrolling videos all see themselves in it; no tools, no handshake, no trade.
/// Geometry lives on a 512 canvas and scales; everything stays inside the
/// central 66% so adaptive-icon masks never clip it.
class UstanomiMarkPainter extends CustomPainter {
  const UstanomiMarkPainter({
    this.color = UstanomiTokens.accentAmber,
    this.highlight = true,
  });

  /// Body colour (white for the monochrome / notification variant).
  final Color color;

  /// Warm radial highlight on the body; off below ~96px and for monochrome.
  final bool highlight;

  /// Body path on the 512 canvas: roof peak, symmetric eaves, left wall,
  /// floor sweeping up to the play tip, back along the roof.
  static Path bodyPath(double s) {
    final double k = s / 512;
    return Path()
      ..moveTo(256 * k, 118 * k)
      ..lineTo(134 * k, 236 * k)
      ..lineTo(152 * k, 236 * k)
      ..lineTo(152 * k, 392 * k)
      ..lineTo(400 * k, 300 * k)
      ..lineTo(300 * k, 236 * k)
      ..lineTo(378 * k, 236 * k)
      ..close();
  }

  /// Doorway / play notch: a right-pointing triangle in the lower body.
  static Path notchPath(double s) {
    final double k = s / 512;
    return Path()
      ..moveTo(206 * k, 262 * k)
      ..lineTo(206 * k, 354 * k)
      ..lineTo(298 * k, 308 * k)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    canvas.save();
    // Optical centre: the play tip adds weight on the right.
    canvas.translate((size.width - s) / 2 - 6 * s / 512, (size.height - s) / 2);
    // The doorway is cut out of the body, so whatever is behind shows through.
    final Path body =
        Path.combine(PathOperation.difference, bodyPath(s), notchPath(s));
    // Fill + same-colour round-joined stroke = rounded, friendly vertices
    // without a visible outline.
    canvas.drawPath(
        body,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12 * s / 512
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(body, Paint()..color = color);
    if (highlight && s >= 96) {
      final Offset c = Offset(300 * s / 512, 300 * s / 512);
      final double r = 260 * s / 512;
      canvas.save();
      canvas.clipPath(body);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: <Color>[
            const Color(0xFFFBBF24).withValues(alpha: 0.35),
            const Color(0x00FBBF24),
          ]).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(UstanomiMarkPainter old) =>
      old.color != color || old.highlight != highlight;
}

/// The mark as a widget. [tile] draws the navy rounded tile behind it
/// (launcher icon / splash); without it the mark sits on whatever is behind.
class UstanomiMark extends StatelessWidget {
  const UstanomiMark({
    super.key,
    required this.size,
    this.tile = false,
    this.color = UstanomiTokens.accentAmber,
    this.scale = 1,
  });

  final double size;
  final bool tile;
  final Color color;

  /// Shrinks the mark inside its box (adaptive foreground uses ~0.8).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final Widget mark = CustomPaint(
      size: Size.square(size * scale),
      painter: UstanomiMarkPainter(
          color: color, highlight: color == UstanomiTokens.accentAmber),
    );
    if (!tile) {
      return SizedBox.square(dimension: size, child: Center(child: mark));
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 112 / 512),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[UstanomiTokens.bgSurface, UstanomiTokens.bgPrimary],
        ),
      ),
      child: mark,
    );
  }
}
