import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'iOS PrivacyInfo.xcprivacy exists and declares non-tracking, data types, and required reason APIs',
      () {
    final File f = File('ios/Runner/PrivacyInfo.xcprivacy');
    expect(f.existsSync(), isTrue,
        reason: 'ios/Runner/PrivacyInfo.xcprivacy must exist');
    final String xml = f.readAsStringSync();
    expect(xml.contains('<key>NSPrivacyTracking</key>'), isTrue);
    expect(xml.contains('<false/>'), isTrue);
    for (final String dataType in <String>[
      'NSPrivacyCollectedDataTypeName',
      'NSPrivacyCollectedDataTypePhoneNumber',
      'NSPrivacyCollectedDataTypePhotosorVideos',
      'NSPrivacyCollectedDataTypeOtherUserContent',
      'NSPrivacyCollectedDataTypeUserID',
      'NSPrivacyCollectedDataTypePaymentInfo',
      'NSPrivacyCollectedDataTypePhysicalAddress',
      'NSPrivacyCollectedDataTypeEmailsOrTextMessages',
      'NSPrivacyCollectedDataTypePurchaseHistory',
      'NSPrivacyCollectedDataTypeDeviceID',
      'NSPrivacyCollectedDataTypeSensitiveInfo',
      'NSPrivacyCollectedDataTypeCrashData',
    ]) {
      expect(xml.contains(dataType), isTrue, reason: 'Missing $dataType');
    }
    for (final String reason in <String>[
      'CA92.1',
      'C617.1',
      '35F9.1',
      'E174.1'
    ]) {
      expect(xml.contains('<string>$reason</string>'), isTrue,
          reason: 'Missing API reason $reason');
    }
  });

  test(
      'iOS project.pbxproj bundles PrivacyInfo.xcprivacy in Runner PBXResourcesBuildPhase',
      () {
    final String pbx =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(pbx.contains('PrivacyInfo.xcprivacy /* PrivacyInfo.xcprivacy */'),
        isFalse);
    expect(pbx.contains('path = PrivacyInfo.xcprivacy;'), isTrue);
    final families = RegExp(r'TARGETED_DEVICE_FAMILY = ([^;]+);')
        .allMatches(pbx)
        .map((m) => m.group(1));
    expect(families, <String>['1', '1', '1']);
    expect(pbx.contains('PrivacyInfo.xcprivacy in Resources'), isTrue);
  });

  test(
      'iOS Info.plist declares ITSAppUsesNonExemptEncryption=false, Turkish permissions, and portrait lock',
      () {
    final String plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist.contains('<key>ITSAppUsesNonExemptEncryption</key>'), isTrue);
    expect(plist.contains('<key>CFBundleDisplayName</key>'), isTrue);
    expect(plist.contains('<string>Ustanomi</string>'), isTrue);
    expect(plist.contains('<key>NSCameraUsageDescription</key>'), isTrue);
    expect(plist.contains('<key>NSMicrophoneUsageDescription</key>'), isTrue);
    expect(plist.contains('<key>NSPhotoLibraryUsageDescription</key>'), isTrue);
    expect(plist.contains('fotoğraf'), isTrue,
        reason:
            'Photo library description should cover photos as well as videos');
    expect(plist.contains('UIInterfaceOrientationLandscapeLeft'), isFalse,
        reason: 'Portrait-only app must not advertise landscape orientations');
    expect(plist.contains('UIInterfaceOrientationLandscapeRight'), isFalse);
  });
}
