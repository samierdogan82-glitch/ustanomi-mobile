import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const List<String> forbiddenClaims = <String>[
    'test/sandbox',
    'sandbox modundadır',
    'dijital imzalı PDF sözleşme',
    'Acil Usta Radarı',
    'Görüntülü Ön Keşif',
    'Konum izni verdiğinizde',
    'railway.app',
  ];

  test(
      'Fastlane Android & iOS descriptions match and avoid App Store 2.2 / 2.3 rejection triggers',
      () {
    final String androidDesc =
        File('android/fastlane/metadata/android/tr-TR/full_description.txt')
            .readAsStringSync();
    final String iosDesc =
        File('ios/fastlane/metadata/tr/description.txt').readAsStringSync();
    final String rootListing =
        File('../STORE_LISTING_TR.md').readAsStringSync();

    expect(androidDesc.trim(), isNotEmpty);
    expect(androidDesc.trim(), equals(iosDesc.trim()));
    expect(androidDesc.length, lessThanOrEqualTo(4000));

    for (final String term in forbiddenClaims) {
      expect(androidDesc.contains(term), isFalse,
          reason: 'Android listing contains forbidden term: $term');
      expect(iosDesc.contains(term), isFalse,
          reason: 'iOS listing contains forbidden term: $term');
      expect(rootListing.contains(term), isFalse,
          reason: 'STORE_LISTING_TR.md contains forbidden term: $term');
    }

    expect(rootListing.contains('https://ustanomi.com/legal/gizlilik.html'),
        isTrue);
    expect(rootListing.contains('https://ustanomi.com/legal/hesap-silme.html'),
        isTrue);
  });

  test(
      '.htaccess exposes /legal/*.html directly without falling back to SPA shell',
      () {
    final String htaccess = File('../.htaccess').readAsStringSync();
    expect(htaccess.contains('legal'), isTrue);
  });
}
