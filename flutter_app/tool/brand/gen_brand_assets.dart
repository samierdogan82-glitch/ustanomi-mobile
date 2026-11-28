// Renders the Ustanomi brand assets (launcher icon, adaptive foreground,
// splash logo) from the app's own theme so they never drift from the UI.
//
// Run from flutter_app/:  flutter test tool/brand/gen_brand_assets.dart
// then: dart run flutter_launcher_icons && dart run flutter_native_splash:create
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/theme.dart';

const String _outDir = 'assets/brand';

/// The glyph: amber gradient disc with the handshake mark used on the login
/// screen. [frame] is the fraction of the canvas the disc occupies.
class BrandMark extends StatelessWidget {
  const BrandMark(
      {super.key, required this.size, this.frame = 0.78, this.background});
  final double size;
  final double frame;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final double disc = size * frame;
    return Container(
      width: size,
      height: size,
      color: background ?? Colors.transparent,
      alignment: Alignment.center,
      child: Container(
        width: disc,
        height: disc,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color(0xFFFBBF24),
              UstanomiTokens.accentAmber,
              Color(0xFFEA580C)
            ],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
                color: UstanomiTokens.accentAmber.withValues(alpha: 0.35),
                blurRadius: disc * 0.12,
                offset: Offset(0, disc * 0.04)),
          ],
        ),
        child: Icon(Icons.handshake_rounded,
            size: disc * 0.56, color: Colors.white),
      ),
    );
  }
}

Future<void> _loadMaterialIcons() async {
  // flutter_test ships only a placeholder font; load the real icon font so the
  // handshake renders instead of a box.
  final String sdk = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.path;
  final List<String> candidates = <String>[
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    'C:/Projeler/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final String p in candidates) {
    final File f = File(p);
    if (f.existsSync()) {
      final Uint8List bytes = f.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes))))
          .load();
      return;
    }
  }
  fail('MaterialIcons-Regular.otf not found; set FLUTTER_ROOT.');
}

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
    await tester.runAsync(_loadMaterialIcons);

    // Full-bleed launcher icon (OS applies the mask).
    await _render(
        tester,
        'icon.png',
        const BrandMark(
            size: 512, frame: 0.72, background: UstanomiTokens.bgPrimary),
        1024);
    // Adaptive foreground: content inside the 66% safe zone, transparent.
    await _render(tester, 'icon_foreground.png',
        const BrandMark(size: 512, frame: 0.52), 1024);
    // Splash (pre-12 Android + iOS): logo on the app background colour.
    await _render(
        tester, 'splash.png', const BrandMark(size: 512, frame: 0.6), 768);
    // Android 12 splash: 1152px canvas, icon inside the centre 768px circle.
    await _render(tester, 'splash_android12.png',
        const BrandMark(size: 512, frame: 0.5), 1152);
  });
}
