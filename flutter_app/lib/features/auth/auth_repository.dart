import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';

const String kSendOtpPath = String.fromEnvironment('USTANOMI_SEND_OTP_PATH',
    defaultValue: '/api/send_otp.php');
const String kVerifyOtpPath = String.fromEnvironment('USTANOMI_VERIFY_OTP_PATH',
    defaultValue: '/api/verify_otp.php');

/// Demo code used when no backend is configured.
const String kDemoOtp = '123456';

class OtpVerification {
  const OtpVerification({required this.leadId, required this.message});
  final int leadId;
  final String message;
}

abstract interface class AuthRepository {
  Future<String> sendOtp(
      {required String phone, required String serviceTitle, String? category});
  Future<OtpVerification> verifyOtp(
      {required String phone, required String code, String? serviceTitle});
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
    );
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
    return const OtpVerification(leadId: 1, message: 'Doğrulandı.');
  }
}

final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiAuthRepository(api) : DemoAuthRepository();
});
