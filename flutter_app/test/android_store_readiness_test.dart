import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'AndroidManifest enforces allowBackup=false, usesCleartextTraffic=false, camera/audio permissions, and zero broad media permissions',
      () {
    final String m =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m.contains('android:allowBackup="false"'), isTrue);
    expect(m.contains('android:fullBackupContent="false"'), isTrue);
    expect(m.contains('android:usesCleartextTraffic="false"'), isTrue);
    expect(m.contains('android.permission.CAMERA'), isTrue);
    expect(m.contains('android.permission.RECORD_AUDIO'), isTrue);
    expect(
      m.contains('android.hardware.camera') &&
          m.contains('android:required="false"'),
      isTrue,
    );
    // Google Play Photo Picker policy: never declare broad gallery permissions.
    expect(m.contains('READ_MEDIA_IMAGES'), isFalse);
    expect(m.contains('READ_MEDIA_VIDEO'), isFalse);
    expect(m.contains('MANAGE_EXTERNAL_STORAGE'), isFalse);
    for (final action in <String>['READ', 'WRITE']) {
      expect(
          m,
          contains(
              'android.permission.${action}_EXTERNAL_STORAGE" tools:node="remove"'));
    }
  });

  test(
      'Debug manifest still permits cleartext for local 127.0.0.1 / 10.0.2.2 dev testing',
      () {
    final String dbg =
        File('android/app/src/debug/AndroidManifest.xml').readAsStringSync();
    expect(dbg.contains('android:usesCleartextTraffic="true"'), isTrue);
  });

  test(
      'build.gradle.kts enables R8 minification, resource shrinking, and proguard-rules.pro',
      () {
    final String g = File('android/app/build.gradle.kts').readAsStringSync();
    expect(g.contains('applicationId = "com.ustanomi.app"'), isTrue);
    expect(g.contains('isMinifyEnabled = true'), isTrue);
    expect(g.contains('isShrinkResources = true'), isTrue);
    expect(g.contains('proguard-rules.pro'), isTrue);
    expect(File('android/app/proguard-rules.pro').existsSync(), isTrue);
  });
}
