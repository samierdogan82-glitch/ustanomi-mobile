import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../messages/messages_repository.dart' show kNotificationsPath;
import 'push_transport.dart';

/// Replaced in main() with the Firebase transport when the build has config.
final Provider<PushTransport> pushTransportProvider =
    Provider<PushTransport>((Ref ref) => const NoPushTransport());

final Provider<PushController> pushControllerProvider =
    Provider<PushController>((Ref ref) {
  final PushController c = PushController(
    transport: ref.watch(pushTransportProvider),
    api: ref.watch(apiClientProvider),
  );
  ref.onDispose(c.dispose);
  return c;
});

/// Same rule as notification_deep_link_ok() on the server: an in-app path
/// only, never another site.
bool isSafeInAppLink(String link) =>
    RegExp(r'^/(?!/)[A-Za-z0-9/_.\-]{1,149}$').hasMatch(link) &&
    !link.contains('..');

/// Ties this device's push token to the signed-in account on the server
/// (api/notifications.php register_device / unregister_device).
class PushController {
  PushController({required this.transport, required this.api, this.platform});

  final PushTransport transport;
  final ApiClient api;

  /// Overrides [pushPlatform] in tests.
  final String? platform;

  String? _registeredToken;
  int? _registeredUser;
  StreamSubscription<String>? _refreshSub;

  String? get registeredToken => _registeredToken;

  bool get _enabled =>
      transport.available &&
      api.isConfigured &&
      (platform ?? pushPlatform()) != null;

  /// After sign-in (or an account switch): ask once for permission, then
  /// register the token for [userId]. Never throws: push is optional.
  Future<void> onSignedIn(int userId) async {
    if (!_enabled) return;
    try {
      if (!await transport.requestPermission()) return;
      final String? token = await transport.token();
      if (token == null || token.isEmpty) return;
      await _register(userId, token);
      _refreshSub ??= transport.tokenRefreshes.listen((String t) {
        final int? user = _registeredUser;
        if (user != null) unawaited(_register(user, t).catchError((_) {}));
      });
    } on Object catch (e) {
      debugPrint('Push registration failed: ${e.runtimeType}');
    }
  }

  Future<void> _register(int userId, String token) async {
    if (_registeredUser == userId && _registeredToken == token) return;
    await api.post(kNotificationsPath, <String, Object?>{
      'action': 'register_device',
      'platform': platform ?? pushPlatform(),
      'token': token,
    });
    _registeredUser = userId;
    _registeredToken = token;
  }

  /// Before the session is ended on purpose: tell the server while it still
  /// knows us, then drop the token so nothing more arrives here.
  Future<void> beforeSignOut() async {
    final String? token = _registeredToken;
    if (token == null) return;
    try {
      await api.post(kNotificationsPath, <String, Object?>{
        'action': 'unregister_device',
        'token': token,
      }).timeout(const Duration(seconds: 5));
    } on Object {
      // Offline: deleting the token below still stops the pushes.
    }
    await afterSessionLost();
  }

  /// The session is gone (expired, suspended, signed out elsewhere): the
  /// server cannot be asked any more, so the token itself is invalidated.
  Future<void> afterSessionLost() async {
    if (_registeredToken == null) return;
    _registeredToken = null;
    _registeredUser = null;
    await _refreshSub?.cancel();
    _refreshSub = null;
    try {
      await transport.deleteToken();
    } on Object catch (e) {
      debugPrint('Push token delete failed: ${e.runtimeType}');
    }
  }

  void dispose() {
    _refreshSub?.cancel();
  }
}
