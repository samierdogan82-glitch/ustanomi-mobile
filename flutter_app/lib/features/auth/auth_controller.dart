import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/session/session_store.dart';
import '../legal/legal_texts.dart';
import '../pro_onboarding/pro_application.dart';
import '../profile/avatar_repository.dart';
import '../push/push_controller.dart';
import 'apple_sign_in.dart';
import 'auth_repository.dart';
import 'phone.dart';
import 'saved_accounts.dart';

const String kSwitchExpiredMessage =
    'Bu hesabın oturumu sona ermiş; lütfen tekrar giriş yap.';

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
    this.user,
    this.restoring = false,
    this.suspendedReason,
    this.supportNeeded = false,
    this.sessionExpired = false,
  });

  final OtpStep step;
  final String? phone; // E.164
  final String serviceTitle;
  final bool busy;
  final String? error;
  final String? info;
  final int? leadId;
  final DateTime? resendAvailableAt;

  /// Set when the server answered `OTP_PHONE_LOCKED`, `OTP_LOCKED` or
  /// `PHONE_REVIEW_REQUIRED`: [error] already has the message, this just tells
  /// the screen to also offer the "Destek" action instead of another retry.
  final bool supportNeeded;

  /// Account details once signed in.
  final AuthUser? user;

  /// True while the saved session is being checked at startup.
  final bool restoring;

  /// Set when the server answered `ACCOUNT_SUSPENDED`: the user is signed out
  /// and the router shows `/suspended` with this text until it is cleared.
  final String? suspendedReason;

  bool get isSuspended => suspendedReason != null;

  /// The server session died while signed in (401): the user is a guest
  /// again and the app shows a one-time "oturum süresi doldu" notice.
  final bool sessionExpired;

  bool get isLoggedIn => step == OtpStep.verified;

  /// Signed in but the legal texts changed since the last acceptance: the app
  /// shows the re-consent sheet until [AuthController.acceptTerms] succeeds.
  bool get needsConsent => isLoggedIn && (user?.needsConsent ?? false);
  bool get isPro => user?.isPro ?? false;
  String get displayName => user?.displayName ?? 'Misafir';

  AuthState copyWith({
    OtpStep? step,
    String? phone,
    String? serviceTitle,
    bool? busy,
    String? error,
    String? info,
    int? leadId,
    DateTime? resendAvailableAt,
    AuthUser? user,
    bool? restoring,
    String? suspendedReason,
    bool? supportNeeded,
    bool? sessionExpired,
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
        user: user ?? this.user,
        restoring: restoring ?? this.restoring,
        suspendedReason: suspendedReason ?? this.suspendedReason,
        supportNeeded:
            clearMessages ? false : (supportNeeded ?? this.supportNeeded),
        sessionExpired: sessionExpired ?? this.sessionExpired,
      );
}

const String _kAuthKey = 'auth.user';

/// Store key of the saved account (its presence means "used the app before").
const String kSavedAccountKey = _kAuthKey;

/// Seconds a user must wait before asking for another SMS (backend allows 5 per 5 min).
const Duration kResendCooldown = Duration(seconds: 60);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    // Any call that comes back ACCOUNT_SUSPENDED ends the session app-wide.
    ref.read(apiClientProvider).onAccountSuspended = handleSuspended;
    ref.read(apiClientProvider).onSessionExpired = handleSessionExpired;
    return const AuthState();
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);
  SessionStore get _store => ref.read(sessionStoreProvider);

  /// Startup: bring back the saved session so the user is not asked to sign
  /// in again. With a server, the cookie is validated via /api/me; in demo
  /// mode the saved account is trusted as is.
  Future<void> restore() async {
    if (state.isLoggedIn || state.restoring) return;
    state = state.copyWith(restoring: true);
    try {
      final ApiClient api = ref.read(apiClientProvider);
      await api.restoreSession();
      final String? raw = await _store.read(_kAuthKey);
      if (raw == null) return;
      final Map<String, Object?> saved =
          (jsonDecode(raw) as Map<Object?, Object?>).cast<String, Object?>();
      AuthUser? user = AuthUser.fromJson(saved);
      if (api.isConfigured) {
        try {
          user = await _repo.currentUser(); // null = session expired
        } on ApiException {
          // Offline: keep the saved identity until the server says otherwise.
        }
      }
      if (user == null) {
        await _store.delete(_kAuthKey);
        return;
      }
      final String? phone = saved['phone'] as String?;
      final int? leadId = int.tryParse('${saved['leadId'] ?? ''}');
      // Also lists accounts signed in before "Hesap değiştir" existed.
      await _persist(user, phone, leadId);
      state = state.copyWith(
        step: OtpStep.verified,
        phone: phone,
        leadId: leadId,
        user: user,
      );
    } on Object {
      await _store.delete(_kAuthKey);
    } finally {
      state = state.copyWith(restoring: false);
    }
  }

  /// Saves the signed-in account (and, for "Hesap değiştir", its current
  /// server session in the device's account list).
  Future<void> _persist(AuthUser user, String? phone, int? leadId) async {
    final ApiClient api = ref.read(apiClientProvider);
    final SavedAccountsStore accounts = _accounts;
    final SavedAccount account = SavedAccount(
        user: user,
        phone: phone,
        cookies: Map<String, String>.of(api.sessionCookies),
        csrfToken: api.csrfToken,
        refreshToken: api.refreshToken);
    await _store.write(
        _kAuthKey,
        jsonEncode(<String, Object?>{
          ...user.toJson(),
          'phone': phone,
          'leadId': leadId,
        }));
    await accounts.upsert(account);
    if (ref.mounted) ref.invalidate(savedAccountsProvider);
  }

  SavedAccountsStore get _accounts => SavedAccountsStore(_store);

  /// "Hesap ekle": keeps the current account (its server session stays valid
  /// for switching back) and opens a fresh, signed-out session.
  Future<void> addAccount() async {
    final AuthUser? current = state.user;
    if (current != null) await _persist(current, state.phone, state.leadId);
    ref.read(apiClientProvider).resetSession();
    await _store.delete(_kAuthKey);
    state = const AuthState();
  }

  /// "Hesap değiştir": puts the saved account's session back. When the server
  /// no longer knows that session, the account is dropped from the list.
  Future<void> switchAccount(int userId) async {
    if (state.busy || state.user?.id == userId) return;
    final List<SavedAccount> saved = await _accounts.read();
    final Iterable<SavedAccount> match =
        saved.where((SavedAccount a) => a.user.id == userId);
    if (match.isEmpty) return;
    final SavedAccount target = match.first;
    final AuthUser? current = state.user;
    if (current != null) await _persist(current, state.phone, state.leadId);

    final ApiClient api = ref.read(apiClientProvider);
    await api.useSession(target.cookies, target.csrfToken,
        refreshToken: target.refreshToken);
    AuthUser? user = target.user;
    if (api.isConfigured) {
      try {
        user = await _repo.currentUser(); // null = that session expired
      } on ApiException {
        // Offline: trust the saved copy until the server says otherwise.
      }
    }
    if (user == null) {
      await _accounts.remove(userId);
      ref.invalidate(savedAccountsProvider);
      api.resetSession();
      await _store.delete(_kAuthKey);
      state = const AuthState(error: kSwitchExpiredMessage);
      return;
    }
    await _persist(user, target.phone, null);
    state = AuthState(step: OtpStep.verified, phone: target.phone, user: user);
  }

  /// Saves the profile on the server (or demo) and updates the signed-in user.
  Future<void> updateProfile(ProfileUpdate update) async {
    final AuthUser? current = state.user;
    if (current == null) throw ApiException('Önce giriş yapın.');
    final AuthUser saved = await _repo.updateProfile(update);
    // Keep the role/id we trust; take the editable fields from the server.
    final AuthUser merged = current.copyWith(
      displayName: saved.displayName,
      handle: saved.handle ?? current.handle,
      city: saved.city,
      district: saved.district,
      serviceDistricts: saved.serviceDistricts,
      workMode: saved.workMode,
      hasWorkshopAddress: saved.hasWorkshopAddress,
      professionTitle: saved.professionTitle,
      // Only a form that sent a bio changes it (an empty one clears it).
      bio: update.bio == null ? current.bio : saved.bio,
      clearBio: update.bio != null && saved.bio == null,
    );
    state = state.copyWith(user: merged);
    await _persist(merged, state.phone, state.leadId);
  }

  /// Uploads a new profile photo (the server strips EXIF) and shows it.
  Future<void> changeAvatar(String filePath) async {
    final AuthUser? current = state.user;
    if (current == null) throw ApiException('Önce giriş yapın.');
    final String? url =
        await ref.read(avatarRepositoryProvider).upload(filePath);
    if (url == null) throw ApiException('Fotoğraf yüklenemedi.');
    final AuthUser merged = current.copyWith(avatarUrl: url);
    state = state.copyWith(user: merged);
    await _persist(merged, state.phone, state.leadId);
  }

  Future<void> removeAvatar() async {
    final AuthUser? current = state.user;
    if (current == null) throw ApiException('Önce giriş yapın.');
    await ref.read(avatarRepositoryProvider).remove();
    final AuthUser merged = current.copyWith(clearAvatar: true);
    state = state.copyWith(user: merged);
    await _persist(merged, state.phone, state.leadId);
  }

  /// Fresh counts / bio from the server (profile header). Silent offline.
  Future<void> refreshUser() async {
    final AuthUser? current = state.user;
    if (current == null || !ref.read(apiClientProvider).isConfigured) return;
    try {
      final AuthUser? fresh = await _repo.currentUser();
      if (fresh == null || !ref.mounted || state.user?.id != fresh.id) return;
      state = state.copyWith(user: fresh);
      await _persist(fresh, state.phone, state.leadId);
    } on ApiException {
      // Keep what is shown; the next refresh retries.
    }
  }

  /// Unlike silent profile refresh, the review screen must expose failed reads.
  Future<void> reloadProReview() async {
    final owner = state.user;
    if (!state.isLoggedIn ||
        owner == null ||
        state.isSuspended ||
        state.needsConsent) {
      throw ApiException('Oturumunu kontrol et.');
    }
    final fresh = await _repo.currentUser();
    if (!ref.mounted ||
        !identical(state.user, owner) ||
        fresh == null ||
        fresh.id != owner.id ||
        !fresh.isPro ||
        !(fresh.kycPending ||
            fresh.kycRejected ||
            (fresh.kycStatus == 'APPROVED' && fresh.isVerifiedMaster))) {
      throw ApiException('Durum doğrulanamadı.');
    }
    state = state.copyWith(user: fresh);
    await _persist(fresh, state.phone, state.leadId);
  }

  /// Submits the pro application; on success the signed-in user becomes a
  /// MASTER whose KYC waits for review (profile shows the status card).
  Future<void> becomePro(ProApplication application) async {
    final AuthUser? current = state.user;
    if (current == null) throw ApiException('Önce giriş yapın.');
    if (!state.isLoggedIn ||
        state.isSuspended ||
        state.needsConsent ||
        !current.canApplyForPro ||
        application.validate().isNotEmpty) {
      throw ApiException('Başvuru için bilgilerini ve oturumunu kontrol et.');
    }
    final AuthUser saved = await _repo.becomePro(application);
    if (!ref.mounted ||
        !identical(state.user, current) ||
        !state.isLoggedIn ||
        saved.id != current.id ||
        !saved.isPro ||
        saved.isVerifiedMaster ||
        !saved.kycPending) {
      throw ApiException('Başvuru durumu doğrulanamadı.');
    }
    final AuthUser merged = current.copyWith(
      displayName: saved.displayName,
      role: saved.role,
      handle: saved.handle ?? current.handle,
      isVerifiedMaster: saved.isVerifiedMaster,
      city: saved.city,
      district: saved.district,
      serviceDistricts: saved.serviceDistricts,
      workMode: saved.workMode,
      hasWorkshopAddress: saved.hasWorkshopAddress,
      professionTitle: saved.professionTitle,
      kycStatus: saved.kycStatus,
      kycRejectionReason: saved.kycRejectionReason,
      clearRejectionReason: saved.kycRejectionReason == null,
    );
    state = state.copyWith(user: merged);
    await _persist(merged, state.phone, state.leadId);
  }

  /// An empty [serviceTitle] is a plain sign-in (no lead); a title is the
  /// quote flow, where verify also opens the service request.
  Future<void> requestCode(
      {required String rawPhone, String serviceTitle = ''}) async {
    if (state.busy) return;
    final String? phone = normalizeTrMobile(rawPhone);
    final String title = serviceTitle.trim();
    if (phone == null) {
      state = state.copyWith(
          error: 'Geçerli bir cep telefonu girin (5XX XXX XX XX).');
      return;
    }
    if (title.isNotEmpty && title.length < 3) {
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
      state = state.copyWith(
          busy: false, error: e.message, supportNeeded: e.needsOtpSupport);
    }
  }

  Future<void> resend() async {
    final DateTime? at = state.resendAvailableAt;
    if (state.phone == null || (at != null && DateTime.now().isBefore(at))) {
      return;
    }
    await requestCode(rawPhone: state.phone!, serviceTitle: state.serviceTitle);
  }

  /// [ageConfirmed] is the "18 yaşından büyüğüm, koşulları kabul ediyorum"
  /// checkbox of the code step; without it nothing is sent.
  Future<void> verify(String code, {bool ageConfirmed = false}) async {
    if (state.busy || state.phone == null) return;
    if (!isValidOtp(code)) {
      state = state.copyWith(error: 'Kod 6 haneli olmalı.');
      return;
    }
    if (!ageConfirmed) {
      state = state.copyWith(error: kConsentAgeMessage);
      return;
    }
    state = state.copyWith(busy: true, clearMessages: true);
    try {
      final OtpVerification v = await _repo.verifyOtp(
          phone: state.phone!,
          code: code,
          serviceTitle: state.serviceTitle.isEmpty ? null : state.serviceTitle,
          ageConfirmed: true,
          termsVersion: kLegalVersion);
      final AuthUser? user = v.user;
      if (user == null || user.id <= 0) {
        // Verified but no account in the answer: never save a made-up user.
        state = state.copyWith(
            busy: false, error: 'Giriş tamamlanamadı. Lütfen tekrar deneyin.');
        return;
      }
      await _persist(user, state.phone, v.leadId);
      state = state.copyWith(
          step: OtpStep.verified,
          busy: false,
          leadId: v.leadId,
          user: user,
          info: v.message);
    } on ApiException catch (e) {
      state = state.copyWith(
          busy: false, error: e.message, supportNeeded: e.needsOtpSupport);
    }
  }

  /// Sign in with Apple: server nonce -> Apple sheet (with its SHA-256) ->
  /// api/apple_login.php. Closing the Apple sheet is not an error.
  Future<void> signInWithApple({required bool ageConfirmed}) async {
    if (state.busy) return;
    if (!ageConfirmed) {
      state = state.copyWith(error: kConsentAgeMessage);
      return;
    }
    state = state.copyWith(busy: true, clearMessages: true);
    try {
      final AppleAuthRepository apple = ref.read(appleAuthRepositoryProvider);
      final String nonce = await apple.requestNonce();
      final AppleCredential? credential = await ref
          .read(appleSignInGatewayProvider)
          .signIn(hashedNonce: appleHashedNonce(nonce));
      if (credential == null) {
        state = state.copyWith(busy: false);
        return;
      }
      final AuthUser user =
          await apple.signIn(credential: credential, ageConfirmed: true);
      await _persist(user, null, null);
      state = state.copyWith(step: OtpStep.verified, busy: false, user: user);
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, error: e.message);
    } on Object {
      state = state.copyWith(busy: false, error: kAppleSignInFailedMessage);
    }
  }

  void editPhone() => state = AuthState(serviceTitle: state.serviceTitle);

  /// Re-consent sheet: records the acceptance of the current legal texts and
  /// clears `needsConsent` on the signed-in user (also in the saved session).
  Future<void> acceptTerms() async {
    final AuthUser? current = state.user;
    if (current == null) throw ApiException('Önce giriş yapın.');
    await _repo.acceptTerms(); // throws when the server refuses
    final AuthUser merged = current.copyWith(needsConsent: false);
    state = state.copyWith(user: merged);
    await _persist(merged, state.phone, state.leadId);
  }

  /// Server said the account is suspended: drop everything local (the server
  /// already destroyed its session, so no logout call) and keep the reason for
  /// the `/suspended` page. Idempotent: repeated 403s change nothing.
  Future<void> handleSuspended(ApiException error) async {
    if (!error.isAccountSuspended || state.isSuspended) return;
    final int? userId = state.user?.id;
    state = AuthState(suspendedReason: error.message);
    // ApiClient calls this without awaiting: sign-out must happen first.
    ref.read(apiClientProvider).resetSession();
    await _store.delete(_kAuthKey);
    if (userId != null) await _forget(userId);
  }

  /// Leaves the suspension page as a signed-out visitor.
  void clearSuspension() {
    if (state.isSuspended) state = const AuthState();
  }

  /// Ends this account's session; other saved accounts stay on the device.
  Future<void> logout() async {
    final int? userId = state.user?.id;
    // While the session still exists: the server forgets this device.
    await ref.read(pushControllerProvider).beforeSignOut();
    state = const AuthState();
    if (userId != null) await _forget(userId);
    await _store.delete(_kAuthKey);
    try {
      await _repo.signOut();
    } finally {
      // Whatever the server said, this device forgets the session.
      ref.read(apiClientProvider).resetSession();
    }
  }

  /// The server no longer knows our cookie (PHP session expired or was
  /// destroyed): become a guest without calling the server, keep nothing of
  /// the dead session, and flag it so the UI can say why.
  Future<void> handleSessionExpired(ApiException e) async {
    if (!state.isLoggedIn) return;
    final int? userId = state.user?.id;
    state = const AuthState(sessionExpired: true);
    await _store.delete(_kAuthKey);
    if (userId != null) await _forget(userId);
  }

  /// Called once the notice was shown.
  void acknowledgeSessionExpired() {
    if (state.sessionExpired) state = state.copyWith(sessionExpired: false);
  }

  Future<void> _forget(int userId) async {
    await _accounts.remove(userId);
    if (ref.mounted) ref.invalidate(savedAccountsProvider);
  }
}

final NotifierProvider<AuthController, AuthState> authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
