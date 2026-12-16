import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/brand_mark.dart';
import 'package:ustanomi_flutter/app/theme.dart';

void main() {
  testWidgets('wordmark and slogan fit the compact header on both backgrounds',
      (WidgetTester tester) async {
    for (final bool dark in <bool>[false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            height: 52,
            child: UstanomiWordmark(width: 88, onDark: dark),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('İşin ustası burada'), findsOneWidget);
      final SvgPicture logo =
          tester.widget<SvgPicture>(find.byType(SvgPicture));
      expect(
          (logo.bytesLoader as SvgAssetLoader).assetName,
          dark
              ? 'assets/brand/ustanomi-logo-acik.svg'
              : 'assets/brand/ustanomi-logo.svg');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('restore splash uses the approved bubble and slogan',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(child: UstanomiLaunchBrand()),
    ));
    await tester.pumpAndSettle();
    final Image image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName,
        'assets/brand/icon_foreground.png');
    expect(find.text(UstanomiWordmark.slogan), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('tokens: amber on navy stays high contrast', () {
    double lum(Color c) {
      double ch(double v) =>
          v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) * 2.4.toDouble();
      return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }

    final double ratio = (lum(UstanomiTokens.accentAmber) + 0.05) /
        (lum(UstanomiTokens.bgPrimary) + 0.05);
    expect(ratio, greaterThan(4.5));
  });
}
