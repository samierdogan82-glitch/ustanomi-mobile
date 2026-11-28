import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';

const String kSendOtpPath = String.fromEnvironment('USTANOMI_SEND_OTP_PATH',
    defaultValue: '/api/send_otp.php');
const String kVerifyOtpPath = String.fromEnvironment('USTANOMI_VERIFY_OTP_PATH',
    defaultValue: '/api/verify_otp.php');

/// Demo code used when no backend is configured.
const String kDemoOtp = '123456';

const String kMePath =
    String.fromEnvironment('USTANOMI_ME_PATH', defaultValue: '/api/me.php');

/// The signed-in account as the server sees it.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.displayName,
    required this.role,
    this.handle,
    this.isVerifiedMaster = false,
  });
  final int id;
  final String displayName;
  final String role; // CUSTOMER | MASTER | ADMIN
  final String? handle; // with '@'
  final bool isVerifiedMaster;

  bool get isPro => role == 'MASTER';

  factory AuthUser.fromJson(Map<String, Object?> j) => AuthUser(
        id: int.tryParse('${j['id'] ?? j['userId'] ?? 0}') ?? 0,
        displayName: '${j['fullName'] ?? 'Kullanıcı'}',
        role: '${j['role'] ?? 'CUSTOMER'}',
        handle: j['handle'] as String?,
        isVerifiedMaster: j['isVerifiedMaster'] == true,
      );
}

class OtpVerification {
  const OtpVerification(
      {required this.leadId, required this.message, this.user});
  final int leadId;
  final String message;
  final AuthUser? user;
}

abstract interface class AuthRepository {
  Future<String> sendOtp(
      {required String phone, required String serviceTitle, String? category});
  Future<OtpVerification> verifyOtp(
      {required String phone, required String code, String? serviceTitle});

  /// Who the persisted session belongs to; null when it is gone or expired.
  Future<AuthUser?> currentUser();

  Future<void> signOut();
}

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._api);
  final ApiClient _api;

  @override
  Future<String> sendOtp(
      {required String phone,
      required String serviceTitle,
      String? category}) async {
    final Object? r = await _api.post(kSendOtpPath, <String, Object?>{
      'phone': phone,
      'serviceTitle': serviceTitle,
      if (category != null) 'category': category,
    });
    return r is Map && r['message'] is String
        ? r['message'] as String
        : 'Kod gönderildi.';
  }

  @override
  Future<OtpVerification> verifyOtp(
      {required String phone,
      required String code,
      String? serviceTitle}) async {
    final Object? r = await _api.post(kVerifyOtpPath, <String, Object?>{
      'phone': phone,
      'otp': code,
      if (serviceTitle != null) 'serviceTitle': serviceTitle,
    });
    if (r is! Map || r['verified'] == false) {
      throw ApiException(r is Map && r['message'] is String
          ? r['message'] as String
          : 'Kod doğrulanamadı.');
    }
    return OtpVerification(
      leadId: int.tryParse('${r['leadId'] ?? r['lead_id'] ?? 0}') ?? 0,
      message: r['message'] is String ? r['message'] as String : 'Doğrulandı.',
      user: r['userId'] != null
          ? AuthUser.fromJson(r.cast<String, Object?>())
          : null,
    );
  }

  @override
  Future<AuthUser?> currentUser() async {
    if (!_api.hasSession) return null;
    try {
      final Object? r = await _api.get(kMePath);
      final Object? u = r is Map ? r['user'] : null;
      return u is Map ? AuthUser.fromJson(u.cast<String, Object?>()) : null;
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) return null;
      rethrow; // offline: keep the local session, the caller decides
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _api.post(kMePath, <String, Object?>{'action': 'logout'});
    } on ApiException {
      // Server session may already be gone; local state is cleared anyway.
    }
    _api.resetSession();
  }
}

/// Offline stand-in so the full flow can be tried without a server.
class DemoAuthRepository implements AuthRepository {
  @override
  Future<String> sendOtp(
      {required String phone,
      required String serviceTitle,
      String? category}) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return 'Demo modu: kod $kDemoOtp';
  }

  @override
  Future<OtpVerification> verifyOtp(
      {required String phone,
      required String code,
      String? serviceTitle}) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (code != kDemoOtp) {
      throw ApiException('Girilen SMS doğrulama kodu hatalı.', statusCode: 401);
    }
    if (isDemoProPhone(phone)) {
      return const OtpVerification(
          leadId: 0,
          message: 'Doğrulandı (usta).',
          user: AuthUser(
              id: 2,
              displayName: 'Usta Demo',
              role: 'MASTER',
              handle: '@demo.usta',
              isVerifiedMaster: true));
    }
    return const OtpVerification(
        leadId: 1,
        message: 'Doğrulandı.',
        user: AuthUser(id: 1, displayName: 'Siz', role: 'CUSTOMER'));
  }

  /// Demo convention: a 555 number signs in as a verified pro.
  static bool isDemoProPhone(String phone) {
    String d = phone.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('90')) d = d.substring(2);
    if (d.startsWith('0')) d = d.substring(1);
    return d.startsWith('555');
  }

  @override
  Future<AuthUser?> currentUser() async => null; // demo persists via the store

  @override
  Future<void> signOut() async {}
}

final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiAuthRepository(api) : DemoAuthRepository();
});
