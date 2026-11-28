// Renders the Ustanomi brand assets (launcher icon, adaptive foreground and
// monochrome layers, splash logos) from the app's own mark
// (lib/app/brand_mark.dart) so they never drift from the UI.
//
// Run from flutter_app/:  flutter test tool/brand/gen_brand_assets.dart
// then: dart run flutter_launcher_icons && dart run flutter_native_splash:create
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/brand_mark.dart';

const String _outDir = 'assets/brand';

Future<void> _render(WidgetTester tester, String file, Widget w, int px) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: RepaintBoundary(key: key, child: w)),
  ));
  await tester.pump();
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await boundary.toImage(pixelRatio: px / 512);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File out = File('$_outDir/$file');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(data!.buffer.asUint8List());
    expect(img.width, px);
  });
}

void main() {
  testWidgets('generate brand assets', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Full-bleed launcher icon (OS applies the mask).
    await _render(
        tester, 'icon.png', const UstanomiMark(size: 512, tile: true), 1024);
    // Adaptive foreground: body inside the 66% safe zone, transparent.
    await _render(tester, 'icon_foreground.png',
        const UstanomiMark(size: 512, scale: 0.8), 1024);
    // Monochrome (themed icons): white body, see-through doorway.
    await _render(tester, 'icon_monochrome.png',
        const UstanomiMark(size: 512, scale: 0.8, color: Colors.white), 1024);
    // Splash (pre-12 Android + iOS): mark on the app background colour.
    await _render(
        tester, 'splash.png', const UstanomiMark(size: 512, scale: 0.7), 768);
    // Android 12 splash: 1152px canvas, icon inside the centre 768px circle.
    await _render(tester, 'splash_android12.png',
        const UstanomiMark(size: 512, scale: 0.55), 1152);
  });
}
