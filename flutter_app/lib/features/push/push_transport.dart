import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Firebase settings come from `--dart-define`s (no google-services.json or
/// GoogleService-Info.plist in the repo). Without them push stays off and the
/// app keeps its in-app notifications only.
const String kFcmProjectId = String.fromEnvironment('USTANOMI_FCM_PROJECT_ID');
const String kFcmSenderId = String.fromEnvironment('USTANOMI_FCM_SENDER_ID');
const String kFcmApiKey = String.fromEnvironment('USTANOMI_FCM_API_KEY');
const String kFcmAndroidAppId =
    String.fromEnvironment('USTANOMI_FCM_ANDROID_APP_ID');
const String kFcmIosAppId = String.fromEnvironment('USTANOMI_FCM_IOS_APP_ID');
const String kIosBundleId = String.fromEnvironment('USTANOMI_IOS_BUNDLE_ID',
    defaultValue: 'com.ustanomi.app');

/// What the server's device_push_tokens.platform calls this device; null
/// where push is not supported (web, desktop).
String? pushPlatform() {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'ANDROID',
    TargetPlatform.iOS => 'IOS',
    _ => null,
  };
}

/// Options for this platform, or null when the build has no Firebase config.
FirebaseOptions? fcmOptions() {
  final String? platform = pushPlatform();
  final String appId = switch (platform) {
    'ANDROID' => kFcmAndroidAppId,
    'IOS' => kFcmIosAppId,
    _ => '',
  };
  if (appId.isEmpty ||
      kFcmProjectId.isEmpty ||
      kFcmSenderId.isEmpty ||
      kFcmApiKey.isEmpty) {
    return null;
  }
  return FirebaseOptions(
    apiKey: kFcmApiKey,
    appId: appId,
    messagingSenderId: kFcmSenderId,
    projectId: kFcmProjectId,
    iosBundleId: platform == 'IOS' ? kIosBundleId : null,
  );
}

/// The device side of push, behind an interface so the app logic is tested
/// without Firebase.
abstract class PushTransport {
  /// False: no Firebase in this build/platform, nothing else is called.
  bool get available;

  /// Asks the OS (iOS, Android 13+); true when notifications may be shown.
  Future<bool> requestPermission();
  Future<String?> token();
  Stream<String> get tokenRefreshes;

  /// Makes the current token invalid at FCM, so a signed-out account's
  /// pushes stop reaching this device even if the server still has it.
  Future<void> deleteToken();

  /// `data.link` of the notification that opened the app from a cold start.
  Future<String?> initialLink();

  /// `data.link` of notifications tapped while the app was in the background.
  Stream<String> get openedLinks;

  /// A push arrived while the app is in front (badges refresh).
  Stream<void> get foregroundMessages;
}

class NoPushTransport implements PushTransport {
  const NoPushTransport();
  @override
  bool get available => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> token() async => null;
  @override
  Stream<String> get tokenRefreshes => const Stream<String>.empty();
  @override
  Future<void> deleteToken() async {}
  @override
  Future<String?> initialLink() async => null;
  @override
  Stream<String> get openedLinks => const Stream<String>.empty();
  @override
  Stream<void> get foregroundMessages => const Stream<void>.empty();
}

String? _linkOf(RemoteMessage m) {
  final Object? link = m.data['link'];
  return link is String && link.isNotEmpty ? link : null;
}

class FirebasePushTransport implements PushTransport {
  FirebasePushTransport._();

  /// Initializes Firebase; falls back to [NoPushTransport] when the build
  /// has no config or initialization fails (push must never stop the app).
  static Future<PushTransport> create() async {
    final FirebaseOptions? options = fcmOptions();
    if (options == null) return const NoPushTransport();
    try {
      await Firebase.initializeApp(options: options);
      return FirebasePushTransport._();
    } on Object catch (e) {
      debugPrint('Push disabled: ${e.runtimeType}');
      return const NoPushTransport();
    }
  }

  FirebaseMessaging get _m => FirebaseMessaging.instance;

  @override
  bool get available => true;

  @override
  Future<bool> requestPermission() async {
    final NotificationSettings s = await _m.requestPermission();
    return s.authorizationStatus == AuthorizationStatus.authorized ||
        s.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> token() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // The FCM token needs the APNs one first; it can lag on a cold start.
      for (int i = 0; i < 5 && await _m.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    // The registration-token API is deprecated in favour of installation IDs
    // (register/onRegistered); scripts/push-worker.php sends to FCM tokens,
    // so this app keeps the token API until the server moves too.
    // ignore: deprecated_member_use
    return _m.getToken();
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _m.onTokenRefresh;

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _m.deleteToken();

  @override
  Future<String?> initialLink() async {
    final RemoteMessage? m = await _m.getInitialMessage();
    return m == null ? null : _linkOf(m);
  }

  @override
  Stream<String> get openedLinks => FirebaseMessaging.onMessageOpenedApp
      .map(_linkOf)
      .where((String? l) => l != null)
      .cast<String>();

  @override
  Stream<void> get foregroundMessages => FirebaseMessaging.onMessage;
}
