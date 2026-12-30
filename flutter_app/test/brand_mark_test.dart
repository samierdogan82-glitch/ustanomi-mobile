import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/brand_mark.dart';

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

bool _gold((int, int, int, int) p) => p.$1 > 210 && p.$2 > 140 && p.$3 < 80;
bool _white((int, int, int, int) p) => p.$1 > 230 && p.$2 > 230 && p.$3 > 230;

void main() {
  testWidgets(
      'mark matches ustanomi-simge-aday: gold speech bubble with white dots + check on #1C1710',
      (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, tile: true), 512);
    // Inside rounded tile corner is #1C1710 dark espresso.
    expect(read(80, 80), (0x1C, 0x17, 0x10, 255));
    // Upper speech bubble body is gold (#F6B21C).
    expect(_gold(read(256, 150)), isTrue, reason: 'bubble body is gold');
    // Left small dot (~x=136, y=232) and second dot (~x=195, y=228) are white.
    expect(_white(read(136, 232)), isTrue, reason: 'first dot is white');
    expect(_white(read(195, 228)), isTrue, reason: 'second dot is white');
    // Checkmark vertex (~x=298, y=268) is white.
    expect(_white(read(298, 268)), isTrue, reason: 'checkmark is white');
  });

  testWidgets('foreground keeps every gold pixel inside the 66% safe zone',
      (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, scale: 0.88), 512);
    const int inset = 80; // ~16% margin each side
    int outside = 0;
    for (int y = 0; y < 512; y += 4) {
      for (int x = 0; x < 512; x += 4) {
        final bool inSafe =
            x >= inset && x < 512 - inset && y >= inset && y < 512 - inset;
        if (!inSafe && read(x, y).$4 > 0 && _gold(read(x, y))) outside++;
      }
    }
    expect(outside, 0);
  });

  testWidgets('still legible at 48px', (WidgetTester tester) async {
    final read =
        await _raster(tester, const UstanomiMark(size: 512, tile: true), 48);
    expect(_gold(read(24, 15)), isTrue, reason: 'bubble survives at 48px');
    expect(_white(read(28, 25)), isTrue, reason: 'check detail survives');
  });

  testWidgets('monochrome variant punches transparent cutouts',
      (WidgetTester tester) async {
    final read = await _raster(
        tester,
        const UstanomiMark(size: 512, color: Colors.white, cutout: true),
        128);
    final (int r, int g, int b, int a) = read(64, 38);
    expect(a, 255);
    expect(r == g && g == b, isTrue, reason: 'white bubble');
    // Second dot (~195/512 * 128 = 49, 228/512 * 128 = 57) is punched transparent.
    expect(read(49, 57).$4, 0, reason: 'dot cutout is transparent');
  });

  test('tokens: gold on espresso stays high contrast', () {
    double lum(Color c) {
      double ch(double v) =>
          v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) * 2.4.toDouble();
      return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }

    final double ratio = (lum(const Color(0xFFF6B21C)) + 0.05) /
        (lum(UstanomiMark.tileBackground) + 0.05);
    expect(ratio, greaterThan(4.5));
  });
}
