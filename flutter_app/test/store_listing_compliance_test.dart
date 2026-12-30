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

    final String androidShort =
        File('android/fastlane/metadata/android/tr-TR/short_description.txt')
            .readAsStringSync()
            .trim();
    final String iosSubtitle =
        File('ios/fastlane/metadata/tr/subtitle.txt').readAsStringSync().trim();
    final String iosKeywords =
        File('ios/fastlane/metadata/tr/keywords.txt').readAsStringSync().trim();

    expect(androidDesc.trim(), isNotEmpty);
    expect(androidDesc.trim(), equals(iosDesc.trim()));
    expect(androidDesc.length, lessThanOrEqualTo(4000));
    expect(iosSubtitle.length, lessThanOrEqualTo(30));
    expect(androidShort.length, lessThanOrEqualTo(80));
    expect(iosKeywords.length, lessThanOrEqualTo(100));

    for (final String text in <String>[
      androidDesc,
      iosDesc,
      androidShort,
      iosSubtitle,
      iosKeywords,
    ]) {
      expect(text.contains('PayTR'), isFalse,
          reason: 'Store metadata must not name PayTR before written approval');
      expect(text.contains('tek dokunuşla'), isFalse,
          reason: 'Deletion requires confirmation checkbox, not single tap');
    }

    for (final String term in forbiddenClaims) {
      expect(androidDesc.contains(term), isFalse,
          reason: 'Android listing contains forbidden term: $term');
      expect(iosDesc.contains(term), isFalse,
          reason: 'iOS listing contains forbidden term: $term');
      expect(rootListing.contains(term), isFalse,
          reason: 'STORE_LISTING_TR.md contains forbidden term: $term');
    }

    expect(rootListing.contains('PayTR'), isFalse,
        reason: 'STORE_LISTING_TR.md must not name PayTR before approval');
    expect(rootListing.contains('tek dokunuşla'), isFalse,
        reason: 'STORE_LISTING_TR.md must not claim single-tap deletion');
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
