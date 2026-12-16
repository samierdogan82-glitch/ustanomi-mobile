import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Approved wordmark. The launcher icon is generated separately.
class UstanomiWordmark extends StatelessWidget {
  const UstanomiWordmark({super.key, this.width = 208, this.onDark});

  final double width;
  final bool? onDark;
  static const String slogan = 'İşin ustası burada';

  @override
  Widget build(BuildContext context) {
    final bool dark = onDark ?? Theme.of(context).brightness == Brightness.dark;
    final bool compact = width < 140;
    return Semantics(
      label: 'Ustanomi. $slogan',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 750 / 190,
              child: SvgPicture.asset(dark
                  ? 'assets/brand/ustanomi-logo-acik.svg'
                  : 'assets/brand/ustanomi-logo.svg'),
            ),
            SizedBox(height: compact ? 2 : 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(slogan,
                  maxLines: 1,
                  style: TextStyle(
                    color: dark ? Colors.white : const Color(0xFF1C1710),
                    fontSize: compact ? 10 : 16,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    decoration: TextDecoration.none,
                  )),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mirrors the icon, wordmark and slogan on the native launch screen.
class UstanomiLaunchBrand extends StatelessWidget {
  const UstanomiLaunchBrand({super.key});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Image.asset('assets/brand/icon_foreground.png',
              width: 136, height: 136, excludeFromSemantics: true),
          const UstanomiWordmark(width: 168, onDark: true),
        ],
      ),
    );
  }
}
