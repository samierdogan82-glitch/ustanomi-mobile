import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session/session_store.dart';
import 'auth_repository.dart';

/// An account signed in on this device, with its own server session so it can
/// be switched back to without a new code ("Hesap değiştir").
class SavedAccount {
  const SavedAccount({
    required this.user,
    this.phone,
    this.cookies = const <String, String>{},
    this.csrfToken,
    this.refreshToken,
  });

  final AuthUser user;
  final String? phone;
  final Map<String, String> cookies;
  final String? csrfToken;

  /// 30-day token that re-creates the server session after it expires.
  final String? refreshToken;

  factory SavedAccount.fromJson(Map<String, Object?> j) => SavedAccount(
        user: AuthUser.fromJson(
            (j['user'] as Map<Object?, Object?>).cast<String, Object?>()),
        phone: j['phone'] as String?,
        cookies: (j['cookies'] as Map<Object?, Object?>? ??
                const <Object?, Object?>{})
            .cast<String, String>(),
        csrfToken: j['csrf'] as String?,
        refreshToken: j['refresh'] as String?,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'user': user.toJson(),
        'phone': phone,
        'cookies': cookies,
        'csrf': csrfToken,
        'refresh': refreshToken,
      };
}

/// The device's account list in secure storage (Keychain / Keystore).
class SavedAccountsStore {
  SavedAccountsStore(this._store);
  final SessionStore _store;
  static const String _key = 'auth.accounts';

  Future<List<SavedAccount>> read() async {
    final String? raw = await _store.read(_key);
    if (raw == null || raw.isEmpty) return const <SavedAccount>[];
    try {
      return (jsonDecode(raw) as List<Object?>)
          .map((Object? e) => SavedAccount.fromJson(
              (e! as Map<Object?, Object?>).cast<String, Object?>()))
          .toList();
    } on Object {
      await _store.delete(_key);
      return const <SavedAccount>[];
    }
  }

  Future<void> _write(List<SavedAccount> accounts) => _store.write(
      _key,
      jsonEncode(accounts
          .map((SavedAccount a) => a.toJson())
          .toList(growable: false)));

  /// Adds the account or replaces the saved copy with the same user id.
  Future<void> upsert(SavedAccount account) async {
    final List<SavedAccount> list = (await read())
        .where((SavedAccount a) => a.user.id != account.user.id)
        .toList()
      ..add(account);
    await _write(list);
  }

  Future<void> remove(int userId) async => _write((await read())
      .where((SavedAccount a) => a.user.id != userId)
      .toList(growable: false));
}

final FutureProvider<List<SavedAccount>> savedAccountsProvider =
    FutureProvider<List<SavedAccount>>((Ref ref) =>
        SavedAccountsStore(ref.watch(sessionStoreProvider)).read());
