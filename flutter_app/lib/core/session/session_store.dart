import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small key/value store for the session cookie, CSRF token and the signed-in
/// phone. Secure storage on devices (Keychain / Keystore); memory in tests.
abstract interface class SessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class MemorySessionStore implements SessionStore {
  final Map<String, String> _m = <String, String>{};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
}

/// Platform secure storage. Any platform error (e.g. no plugin in a bare
/// widget test) degrades to "nothing stored" instead of crashing the app.
class SecureSessionStore implements SessionStore {
  const SecureSessionStore();
  static const FlutterSecureStorage _s = FlutterSecureStorage();

  @override
  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } on Object catch (e) {
      debugPrint('SessionStore read failed: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _s.write(key: key, value: value);
    } on Object catch (e) {
      debugPrint('SessionStore write failed: ${e.runtimeType}');
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _s.delete(key: key);
    } on Object catch (e) {
      debugPrint('SessionStore delete failed: ${e.runtimeType}');
    }
  }
}

final Provider<SessionStore> sessionStoreProvider =
    Provider<SessionStore>((Ref ref) => const SecureSessionStore());
