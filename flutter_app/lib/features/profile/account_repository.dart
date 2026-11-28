import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';

const String kDeleteAccountPath = String.fromEnvironment(
    'USTANOMI_DELETE_ACCOUNT_PATH',
    defaultValue: '/api/delete_account.php');

abstract interface class AccountRepository {
  /// Permanently deletes the account (KVKK). Throws [ApiException] when the
  /// backend refuses, e.g. while money is held in escrow.
  Future<String> deleteAccount();
}

class ApiAccountRepository implements AccountRepository {
  ApiAccountRepository(this._api);
  final ApiClient _api;

  @override
  Future<String> deleteAccount() async {
    final Object? r = await _api.post(kDeleteAccountPath, <String, Object?>{});
    _api.resetSession();
    return r is Map && r['message'] is String
        ? r['message'] as String
        : 'Hesabınız silindi.';
  }
}

class DemoAccountRepository implements AccountRepository {
  @override
  Future<String> deleteAccount() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return 'Demo modu: hesap silindi.';
  }
}

final Provider<AccountRepository> accountRepositoryProvider =
    Provider<AccountRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiAccountRepository(api) : DemoAccountRepository();
});
