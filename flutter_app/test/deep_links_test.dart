import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// App Links / Universal Links wiring for https://ustanomi.com/pro/<handle>.
/// Static checks: the pieces live in four places (Android manifest, iOS
/// entitlements, the two /.well-known files served by the site, the router)
/// and silently stop working when one of them drifts.
void main() {
  const String host = 'ustanomi.com';
  const String appId = 'com.ustanomi.app';

  test('Android: verified https intent filter for /pro/', () {
    final String m =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m.contains('android:autoVerify="true"'), isTrue);
    expect(m.contains('android.intent.category.BROWSABLE'), isTrue);
    expect(
        m.contains(
            'android:scheme="https" android:host="$host" android:pathPrefix="/pro/"'),
        isTrue);
    // No custom scheme: only verified https links may open the app.
    expect(RegExp(r'android:scheme="(?!https")').hasMatch(m), isFalse);
  });

  test('iOS: associated domain for the same host', () {
    final String e = File('ios/Runner/Runner.entitlements').readAsStringSync();
    expect(e.contains('com.apple.developer.associated-domains'), isTrue);
    expect(e.contains('<string>applinks:$host</string>'), isTrue);
  });

  test('router has the /pro/:handle page the link lands on', () {
    final String r = File('lib/app/router.dart').readAsStringSync();
    expect(r.contains("path: '/pro/:handle'"), isTrue);
  });

  test('assetlinks.json names this app and a well-formed fingerprint', () {
    final List<Object?> links = jsonDecode(
            File('../www/.well-known/assetlinks.json').readAsStringSync())
        as List<Object?>;
    final Map<String, Object?> target = ((links.single!
        as Map<String, Object?>)['target']! as Map<String, Object?>);
    expect(target['package_name'], appId);
    final List<Object?> prints =
        target['sha256_cert_fingerprints']! as List<Object?>;
    expect(prints, isNotEmpty);
    for (final Object? p in prints) {
      expect(RegExp(r'^([0-9A-F]{2}:){31}[0-9A-F]{2}$').hasMatch('$p'), isTrue,
          reason: '$p');
    }
  });

  test('apple-app-site-association covers /pro/* for this bundle id', () {
    final Map<String, Object?> aasa = jsonDecode(
        File('../www/.well-known/apple-app-site-association')
            .readAsStringSync()) as Map<String, Object?>;
    final Map<String, Object?> detail = (((aasa['applinks']!
            as Map<String, Object?>)['details']! as List<Object?>)
        .single! as Map<String, Object?>);
    final String id = '${(detail['appIDs']! as List<Object?>).single}';
    expect(id.endsWith('.$appId'), isTrue);
    expect(
        (detail['components']! as List<Object?>)
            .any((Object? c) => (c! as Map<String, Object?>)['/'] == '/pro/*'),
        isTrue);
  });
}
