import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/brand_mark.dart';
import 'package:ustanomi_flutter/app/theme.dart';

/// Renders [w] to raw RGBA at [px] and returns a pixel reader.
Future<(int, int, int, int) Function(int x, int y)> _raster(
    WidgetTester tester, Widget w, int px) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(Center(
      child: RepaintBoundary(
          key: key, child: SizedBox.square(dimension: 512, child: w))));
  await tester.pump();
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late final ByteData data;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: px / 512);
    data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  });
  return (int x, int y) {
    final int i = (y * px + x) * 4;
    return (
      data.getUint8(i),
      data.getUint8(i + 1),
      data.getUint8(i + 2),
      data.getUint8(i + 3)
    );
  };
}

bool _amber((int, int, int, int) p) => p.$1 > 200 && p.$2 > 120 && p.$3 < 90;

void main() {
  testWidgets('mark reads as house + play: body amber, doorway dark',
      (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, tile: true), 512);
    expect(_amber(read(250, 200)), isTrue, reason: 'roof is amber');
    expect(_amber(read(170, 370)), isTrue, reason: 'left wall is amber');
    expect(_amber(read(380, 300)), isTrue, reason: 'play tip is amber');
    expect(_amber(read(236, 308)), isFalse, reason: 'doorway notch is dark');
    expect(read(236, 308).$4, 255, reason: 'tile is opaque');
    expect(_amber(read(40, 40)), isFalse, reason: 'tile corner is navy');
  });

  testWidgets('foreground keeps every amber pixel inside the 66% safe zone',
      (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, scale: 0.8), 512);
    const int inset = 88; // 17% each side -> central 66%
    int outside = 0;
    for (int y = 0; y < 512; y += 4) {
      for (int x = 0; x < 512; x += 4) {
        final bool inSafe =
            x >= inset && x < 512 - inset && y >= inset && y < 512 - inset;
        if (!inSafe && read(x, y).$4 > 0 && _amber(read(x, y))) outside++;
      }
    }
    expect(outside, 0);
  });

  testWidgets('still legible at 48px: three masses survive',
      (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, tile: true), 48);
    expect(_amber(read(24, 19)), isTrue, reason: 'roof');
    expect(_amber(read(22, 29)), isFalse, reason: 'notch still a hole');
    expect(_amber(read(36, 28)), isTrue, reason: 'play tip');
  });

  testWidgets('monochrome variant has no colour', (WidgetTester tester) async {
    final read = await _raster(
        tester, const UstanomiMark(size: 512, color: Colors.white), 128);
    final (int r, int g, int b, int a) = read(44, 90);
    expect(a, 255);
    expect(r == g && g == b, isTrue, reason: 'white body');
    expect(read(59, 77).$4, 0, reason: 'notch transparent');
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
