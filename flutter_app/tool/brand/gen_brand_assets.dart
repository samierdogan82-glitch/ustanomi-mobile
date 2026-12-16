// Compatibility entry point: flutter test tool/brand/gen_brand_assets.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('generate native artwork from the approved SVG', () async {
    final ProcessResult result = await Process.run(
      'node',
      <String>['../scripts/build-wordmark.mjs'],
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
  });
}
