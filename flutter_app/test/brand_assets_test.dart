import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Width/height from a PNG's IHDR chunk.
(int, int) _pngSize(File f) {
  final Uint8List b = f.readAsBytesSync();
  expect(b.length, greaterThan(24), reason: '${f.path} too small');
  expect(b.sublist(1, 4), <int>[0x50, 0x4E, 0x47], reason: 'PNG signature');
  final ByteData d = ByteData.sublistView(b, 16, 24);
  return (d.getUint32(0), d.getUint32(4));
}

void main() {
  // The generator (tool/brand/gen_brand_assets.dart) feeds flutter_launcher_icons
  // and flutter_native_splash; these checks catch a missing or truncated asset
  // before a store build does.
  test('brand source assets exist at the sizes the generators expect', () {
    expect(_pngSize(File('assets/brand/icon.png')), (1024, 1024));
    expect(_pngSize(File('assets/brand/icon_monochrome.png')), (1024, 1024));
    expect(_pngSize(File('assets/brand/icon_foreground.png')), (1024, 1024));
    expect(_pngSize(File('assets/brand/splash.png')), (768, 768));
    expect(_pngSize(File('assets/brand/splash_android12.png')), (1152, 1152));
  });

  test('generated launcher icons and splash are checked in', () {
    for (final String p in <String>[
      'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
      'android/app/src/main/res/drawable-xxxhdpi/splash.png',
      'android/app/src/main/res/drawable-xxxhdpi/android12splash.png',
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
      'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png',
    ]) {
      expect(File(p).existsSync(), isTrue, reason: '$p missing');
    }
    final String launch =
        File('android/app/src/main/res/drawable/launch_background.xml')
            .readAsStringSync();
    expect(launch, contains('splash'), reason: 'native splash not applied');
  });
}
