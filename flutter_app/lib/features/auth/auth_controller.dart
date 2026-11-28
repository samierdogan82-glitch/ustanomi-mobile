import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'auth_repository.dart';
import 'phone.dart';

enum OtpStep { enterPhone, enterCode, verified }

class AuthState {
  const AuthState({
    this.step = OtpStep.enterPhone,
    this.phone,
    this.serviceTitle = '',
    this.busy = false,
    this.error,
    this.info,
    this.leadId,
    this.resendAvailableAt,
  });

  final OtpStep step;
  final String? phone; // E.164
  final String serviceTitle;
  final bool busy;
  final String? error;
  final String? info;
  final int? leadId;
  final DateTime? resendAvailableAt;

  bool get isLoggedIn => step == OtpStep.verified;

  AuthState copyWith({
    OtpStep? step,
    String? phone,
    String? serviceTitle,
    bool? busy,
    String? error,
    String? info,
    int? leadId,
    DateTime? resendAvailableAt,
    bool clearMessages = false,
  }) =>
      AuthState(
        step: step ?? this.step,
        phone: phone ?? this.phone,
        serviceTitle: serviceTitle ?? this.serviceTitle,
        busy: busy ?? this.busy,
        error: clearMessages ? null : (error ?? this.error),
        info: clearMessages ? null : (info ?? this.info),
        leadId: leadId ?? this.leadId,
        resendAvailableAt: resendAvailableAt ?? this.resendAvailableAt,
      );
}

/// Seconds a user must wait before asking for another SMS (backend allows 5 per 5 min).
const Duration kResendCooldown = Duration(seconds: 60);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() => const AuthState();

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> requestCode(
      {required String rawPhone, required String serviceTitle}) async {
    if (state.busy) return;
    final String? phone = normalizeTrMobile(rawPhone);
    final String title = serviceTitle.trim();
    if (phone == null) {
      state = state.copyWith(
          error: 'Geçerli bir cep telefonu girin (5XX XXX XX XX).');
      return;
    }
    if (title.length < 3) {
      state = state.copyWith(
          error: 'Ne yaptırmak istediğinizi kısaca yazın (en az 3 harf).');
      return;
    }
    state = state.copyWith(busy: true, clearMessages: true);
    try {
      final String msg = await _repo.sendOtp(phone: phone, serviceTitle: title);
      state = state.copyWith(
        step: OtpStep.enterCode,
        phone: phone,
        serviceTitle: title,
        busy: false,
        info: msg,
        resendAvailableAt: DateTime.now().add(kResendCooldown),
      );
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
    }
  }

  Future<void> resend() async {
    final DateTime? at = state.resendAvailableAt;
    if (state.phone == null || (at != null && DateTime.now().isBefore(at))) {
      return;
    }
    await requestCode(rawPhone: state.phone!, serviceTitle: state.serviceTitle);
  }

  Future<void> verify(String code) async {
    if (state.busy || state.phone == null) return;
    if (!isValidOtp(code)) {
      state = state.copyWith(error: 'Kod 6 haneli olmalı.');
      return;
    }
    state = state.copyWith(busy: true, clearMessages: true);
    try {
      final OtpVerification v = await _repo.verifyOtp(
          phone: state.phone!, code: code, serviceTitle: state.serviceTitle);
      state = state.copyWith(
          step: OtpStep.verified,
          busy: false,
          leadId: v.leadId,
          info: v.message);
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
    }
  }

  void editPhone() => state = AuthState(serviceTitle: state.serviceTitle);

  void logout() {
    ref.read(apiClientProvider).resetSession();
    state = const AuthState();
  }
}

final NotifierProvider<AuthController, AuthState> authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
