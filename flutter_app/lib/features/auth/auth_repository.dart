import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../legal/legal_texts.dart';
import '../pro_onboarding/pro_application.dart';
import 'phone.dart';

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
    this.city = '',
    this.district = '',
    this.serviceDistricts = const [],
    this.hasWorkshopAddress = false,
    this.workMode = 'ONSITE',
    this.warrantyMonths = 0,
    this.professionTitle = '',
    this.professionMatched = true,
    this.needsConsent = false,
    this.serverTermsVersion,
    this.kycStatus = KycStatus.none,
    this.kycRejectionReason,
    this.bio,
    this.followersCount = 0,
    this.followingCount = 0,
    this.likesCount = 0,
    this.postsCount = 0,
    this.avatarUrl,
  });
  final int id;
  final String displayName;
  final String role; // CUSTOMER | MASTER | ADMIN
  final String? handle; // with '@'
  final bool isVerifiedMaster;
  final String city;

  /// District (ilçe) of the pro's public profile; '' when not set.
  final String district;
  final List<String> serviceDistricts;
  final bool hasWorkshopAddress;

  /// How the pro works: ONSITE / REMOTE / WORKSHOP / HYBRID
  /// (`pro_social_profiles.work_mode`) and the warranty promised in months.
  final String workMode;
  final int warrantyMonths;
  final String professionTitle;
  final bool professionMatched;

  /// True when the account has not accepted the current [kLegalVersion];
  /// the app shows the re-consent sheet until [AuthRepository.acceptTerms].
  final bool needsConsent;

  /// The legal texts version the server publishes now (me.php
  /// `termsVersion`). When it is newer than the one built into this app
  /// ([kLegalVersion]) accepting cannot succeed: the app must be updated.
  final String? serverTermsVersion;
  bool get appOutdatedForLegal =>
      serverTermsVersion != null && serverTermsVersion != kLegalVersion;

  /// Pro application state (`kycStatus`: NONE / PENDING_REVIEW / APPROVED /
  /// REJECTED) and the admin's reason after a rejection.
  final String kycStatus;
  final String? kycRejectionReason;

  /// Profile header (me.php): bio line and TikTok-style counts.
  final String? bio;
  final int followersCount;
  final int followingCount;
  final int likesCount;
  final int postsCount;

  /// Public profile photo URL (api/avatar_upload.php); null = none.
  final String? avatarUrl;

  bool get isPro => role == 'MASTER';
  bool get kycPending => kycStatus == KycStatus.pending;
  bool get kycRejected => kycStatus == KycStatus.rejected;

  /// Customers, and pros whose application was rejected, may apply.
  bool get canApplyForPro =>
      (role == 'CUSTOMER' || isPro) &&
      !isVerifiedMaster &&
      (kycStatus == KycStatus.none || kycRejected);

  factory AuthUser.fromJson(Map<String, Object?> j) => AuthUser(
        id: int.tryParse('${j['id'] ?? j['userId'] ?? 0}') ?? 0,
        displayName: '${j['fullName'] ?? 'Kullanıcı'}',
        role: '${j['role'] ?? 'CUSTOMER'}',
        handle: j['handle'] as String?,
        isVerifiedMaster: j['isVerifiedMaster'] == true,
        city: '${j['city'] ?? ''}',
        district: '${j['district'] ?? ''}',
        serviceDistricts:
            (j['serviceDistricts'] as List?)?.whereType<String>().toList() ??
                const [],
        hasWorkshopAddress: j['hasWorkshopAddress'] == true,
        workMode: '${j['workMode'] ?? 'ONSITE'}',
        warrantyMonths: _count(j['warrantyMonths']),
        professionTitle:
            '${j['professionTitle'] ?? ''}'.replaceAll('&amp;', '&'),
        professionMatched: j['professionMatched'] != false,
        needsConsent: j['needsConsent'] == true,
        serverTermsVersion: j['termsVersion'] is String &&
                (j['termsVersion'] as String).isNotEmpty
            ? j['termsVersion'] as String
            : null,
        kycStatus: '${j['kycStatus'] ?? KycStatus.none}',
        kycRejectionReason:
            (j['rejectionReason'] ?? j['kycRejectionReason']) is String
                ? '${j['rejectionReason'] ?? j['kycRejectionReason']}'
                : null,
        bio: j['bio'] is String && (j['bio'] as String).isNotEmpty
            ? j['bio'] as String
            : null,
        followersCount: _count(j['followersCount']),
        followingCount: _count(j['followingCount']),
        likesCount: _count(j['likesCount']),
        postsCount: _count(j['postsCount']),
        avatarUrl:
            j['avatarUrl'] is String && (j['avatarUrl'] as String).isNotEmpty
                ? j['avatarUrl'] as String
                : null,
      );

  static int _count(Object? v) => int.tryParse('${v ?? 0}') ?? 0;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'fullName': displayName,
        'role': role,
        'handle': handle,
        'isVerifiedMaster': isVerifiedMaster,
        'city': city,
        'district': district,
        'serviceDistricts': serviceDistricts,
        'hasWorkshopAddress': hasWorkshopAddress,
        'workMode': workMode,
        'warrantyMonths': warrantyMonths,
        'professionTitle': professionTitle,
        'professionMatched': professionMatched,
        'needsConsent': needsConsent,
        'termsVersion': serverTermsVersion,
        'kycStatus': kycStatus,
        'rejectionReason': kycRejectionReason,
        'bio': bio,
        'followersCount': followersCount,
        'followingCount': followingCount,
        'likesCount': likesCount,
        'postsCount': postsCount,
        'avatarUrl': avatarUrl,
      };

  AuthUser copyWith(
          {String? displayName,
          String? role,
          String? handle,
          bool? isVerifiedMaster,
          String? city,
          String? district,
          List<String>? serviceDistricts,
          bool? hasWorkshopAddress,
          String? workMode,
          int? warrantyMonths,
          String? professionTitle,
          bool? professionMatched,
          bool? needsConsent,
          String? serverTermsVersion,
          String? kycStatus,
          String? kycRejectionReason,
          bool clearRejectionReason = false,
          String? bio,
          bool clearBio = false,
          int? followersCount,
          int? followingCount,
          int? likesCount,
          int? postsCount,
          String? avatarUrl,
          bool clearAvatar = false}) =>
      AuthUser(
        id: id,
        displayName: displayName ?? this.displayName,
        role: role ?? this.role,
        handle: handle ?? this.handle,
        isVerifiedMaster: isVerifiedMaster ?? this.isVerifiedMaster,
        city: city ?? this.city,
        district: district ?? this.district,
        serviceDistricts: serviceDistricts ?? this.serviceDistricts,
        hasWorkshopAddress: hasWorkshopAddress ?? this.hasWorkshopAddress,
        workMode: workMode ?? this.workMode,
        warrantyMonths: warrantyMonths ?? this.warrantyMonths,
        professionTitle: professionTitle ?? this.professionTitle,
        professionMatched: professionMatched ?? this.professionMatched,
        needsConsent: needsConsent ?? this.needsConsent,
        serverTermsVersion: serverTermsVersion ?? this.serverTermsVersion,
        kycStatus: kycStatus ?? this.kycStatus,
        kycRejectionReason: clearRejectionReason
            ? null
            : (kycRejectionReason ?? this.kycRejectionReason),
        bio: clearBio ? null : (bio ?? this.bio),
        followersCount: followersCount ?? this.followersCount,
        followingCount: followingCount ?? this.followingCount,
        likesCount: likesCount ?? this.likesCount,
        postsCount: postsCount ?? this.postsCount,
        avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      );
}

/// What the profile form sends (`me.php` action update_profile).
class ProfileUpdate {
  const ProfileUpdate(
      {required this.fullName,
      this.city,
      this.district,
      this.serviceDistricts,
      this.workshopAddress,
      this.workMode,
      this.warrantyMonths,
      this.handle,
      this.professionTitle,
      this.bio});
  final String fullName;

  /// Sent as is (trimmed); empty clears it on the server. null = not sent.
  final String? bio;
  final String? city;

  /// Pro profile district; like [bio], '' clears it and null leaves it.
  final String? district;
  final List<String>? serviceDistricts;
  final String? workshopAddress;

  /// Pro only: ONSITE / REMOTE / WORKSHOP / HYBRID, and warranty 0..60
  /// months; null = not sent.
  final String? workMode;
  final int? warrantyMonths;

  static const int kWarrantyMaxMonths = 60;
  static const List<String> kWorkModes = <String>[
    'ONSITE',
    'REMOTE',
    'WORKSHOP',
    'HYBRID'
  ];
  final String? handle; // without '@'
  final String? professionTitle;

  static final RegExp _handleRe = RegExp(r'^[a-z0-9_]{2,64}$');

  String get normalizedHandle =>
      (handle ?? '').trim().replaceFirst('@', '').toLowerCase();

  /// Field -> message; mirrors includes/profile.php.
  Map<String, String> validate({required bool isPro}) {
    final String name = fullName.trim();
    return <String, String>{
      if (name.length < 2 || name.length > 150)
        'fullName': 'Ad soyad 2-150 karakter olmalı.',
      if (normalizedHandle.isNotEmpty && !_handleRe.hasMatch(normalizedHandle))
        'handle': 'Kullanıcı adı 2-64 karakter; harf, rakam ve alt çizgi.',
      if (isPro && (professionTitle ?? '').trim().length > 140)
        'professionTitle': 'Meslek başlığı en fazla 140 karakter olabilir.'
      else if (isPro &&
          (professionTitle ?? '').trim().isNotEmpty &&
          !isKnownProfession(professionTitle!))
        'professionTitle': 'Listeden geçerli bir meslek seçin.',
      if ((bio ?? '').trim().length > 300)
        'bio': 'Biyografi en fazla 300 karakter olabilir.',
      if (isPro && workMode != null && !kWorkModes.contains(workMode))
        'workMode': 'Çalışma şekli geçersiz.',
      if (isPro &&
          workMode == 'WORKSHOP' &&
          workshopAddress != null &&
          workshopAddress!.trim().length < 8)
        'workshopAddress':
            'Atölye çalışması için en az 8 karakterlik atölye adresi girin.',
      if (isPro &&
          warrantyMonths != null &&
          (warrantyMonths! < 0 || warrantyMonths! > kWarrantyMaxMonths))
        'warrantyMonths': 'Garanti süresi 0-$kWarrantyMaxMonths ay olmalı.',
    };
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'action': 'update_profile',
        'fullName': fullName.trim(),
        if ((city ?? '').isNotEmpty) 'city': city,
        if (district != null) 'district': district!.trim(),
        if (serviceDistricts != null) 'serviceDistricts': serviceDistricts,
        if (workshopAddress != null) 'workshopAddress': workshopAddress!.trim(),
        if (workMode != null) 'workMode': workMode,
        if (warrantyMonths != null) 'warrantyMonths': warrantyMonths,
        if (normalizedHandle.isNotEmpty) 'handle': normalizedHandle,
        if ((professionTitle ?? '').trim().isNotEmpty)
          'professionTitle': professionTitle!.trim(),
        if (bio != null) 'bio': bio!.trim(),
      };
}

class OtpVerification {
  const OtpVerification(
      {required this.leadId, required this.message, this.user});
  final int leadId;
  final String message;
  final AuthUser? user;
}

/// Error code of the 400 envelope includes/consent.php returns.
const String kErrorConsentRequired = 'CONSENT_REQUIRED';
const String kConsentAgeMessage =
    '18 yaşından büyük olduğunuzu onaylamanız gerekir.';
const String kConsentVersionMessage =
    'Kullanım Koşulları güncellendi; lütfen güncel metni kabul edin.';
const String kConsentUnderageMessage =
    'Ustanomi 18 yaş ve üzeri kullanıcılar içindir.';

abstract interface class AuthRepository {
  Future<String> sendOtp(
      {required String phone, required String serviceTitle, String? category});

  /// Verifies the code and signs in. [ageConfirmed] is the 18+ checkbox and
  /// [termsVersion] the legal texts version the user accepted; the server
  /// refuses the sign-in (400) without them. [birthDate] is optional
  /// ("YYYY-MM-DD"); a minor is refused.
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = kLegalVersion,
    String? birthDate,
  });

  /// Re-accepts the current legal texts (me.php action=accept_terms) after a
  /// version bump; returns the account with `needsConsent` cleared.
  Future<AuthUser> acceptTerms({String termsVersion = kLegalVersion});

  /// Who the persisted session belongs to; null when it is gone or expired.
  Future<AuthUser?> currentUser();

  /// Saves name/city (and handle/title for pros); returns the stored account.
  Future<AuthUser> updateProfile(ProfileUpdate update);

  /// Customer -> pro switch with a KYC application (`me.php` action
  /// become_pro): the account comes back as MASTER with
  /// `kycStatus` PENDING_REVIEW. 409 when the handle or TCKN is taken.
  Future<AuthUser> becomePro(ProApplication application);

  Future<void> signOut();
}

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._api);
  String _mobile(String input) =>
      normalizeTrMobile(input) ??
      (throw ApiException('Geçerli bir Türkiye cep telefonu numarası girin.',
          errorCode: 'INVALID_PHONE'));
  final ApiClient _api;

  @override
  Future<String> sendOtp(
      {required String phone,
      required String serviceTitle,
      String? category}) async {
    // No title = plain sign-in: send_otp.php purpose=login, verify opens no lead.
    final Object? r = await _api.post(kSendOtpPath, <String, Object?>{
      'phone': _mobile(phone),
      if (serviceTitle.isEmpty)
        'purpose': 'login'
      else
        'serviceTitle': serviceTitle,
      if (category != null) 'category': category,
    });
    return r is Map && r['message'] is String
        ? r['message'] as String
        : 'Kod gönderildi.';
  }

  @override
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = kLegalVersion,
    String? birthDate,
  }) async {
    final Object? r = await _api.post(kVerifyOtpPath, <String, Object?>{
      'phone': _mobile(phone),
      'otp': code,
      if (serviceTitle != null) 'serviceTitle': serviceTitle,
      'ageConfirmed': ageConfirmed,
      'termsVersion': termsVersion,
      if (birthDate != null) 'birthDate': birthDate,
    });
    if (r is! Map || r['verified'] == false) {
      throw ApiException(
        r is Map && r['message'] is String
            ? r['message'] as String
            : 'Kod doğrulanamadı.',
        errorCode: r is Map && r['errorCode'] is String
            ? r['errorCode'] as String
            : null,
      );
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
    // On the web the browser keeps the (HttpOnly) session cookie and the app
    // cannot see it, so only the server can tell whether one exists.
    if (!kIsWeb && !_api.hasSession) return null;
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
  Future<AuthUser> updateProfile(ProfileUpdate update) async {
    final Object? r = await _api.post(kMePath, update.toJson());
    final Object? u = r is Map ? r['user'] : null;
    if (u is! Map) throw ApiException('Profil güncellenemedi.');
    return AuthUser.fromJson(u.cast<String, Object?>());
  }

  @override
  Future<AuthUser> becomePro(ProApplication application) async {
    final Object? r = await _api.post(kMePath, application.toJson());
    final Object? u = r is Map ? r['user'] : null;
    if (u is! Map) throw ApiException('Başvuru kaydedilemedi.');
    return AuthUser.fromJson(u.cast<String, Object?>());
  }

  @override
  Future<AuthUser> acceptTerms({String termsVersion = kLegalVersion}) async {
    final Object? r = await _api.post(kMePath, <String, Object?>{
      'action': 'accept_terms',
      'termsVersion': termsVersion,
    });
    final Object? u = r is Map ? r['user'] : null;
    if (u is! Map) throw ApiException('Onay kaydedilemedi.');
    return AuthUser.fromJson(u.cast<String, Object?>());
  }

  @override
  Future<void> signOut() async {
    try {
      // The refresh token dies with the session (this device only).
      await _api.post(kMePath, <String, Object?>{
        'action': 'logout',
        if (_api.refreshToken != null) 'refreshToken': _api.refreshToken,
      });
    } on Object {
      // Server session may already be gone, or there is no network; local
      // state is cleared anyway.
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
  Future<OtpVerification> verifyOtp({
    required String phone,
    required String code,
    String? serviceTitle,
    required bool ageConfirmed,
    String termsVersion = kLegalVersion,
    String? birthDate,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    // Same gate as includes/consent.php so the demo behaves like the server.
    if (!ageConfirmed) {
      throw ApiException(kConsentAgeMessage,
          statusCode: 400, errorCode: kErrorConsentRequired);
    }
    if (termsVersion != kLegalVersion) {
      throw ApiException(kConsentVersionMessage,
          statusCode: 400, errorCode: kErrorConsentRequired);
    }
    if (birthDate != null && !isAdultBirthDate(birthDate)) {
      throw ApiException(kConsentUnderageMessage,
          statusCode: 400, errorCode: kErrorConsentRequired);
    }
    if (code != kDemoOtp) {
      throw ApiException('Girilen SMS doğrulama kodu hatalı.', statusCode: 401);
    }
    if (isDemoProPhone(phone)) {
      return const OtpVerification(
          leadId: 0,
          message: 'Doğrulandı (uzman).',
          user: AuthUser(
              id: 2,
              displayName: 'Uzman Demo',
              role: 'MASTER',
              handle: '@demo.usta',
              isVerifiedMaster: true,
              kycStatus: KycStatus.approved));
    }
    return OtpVerification(
        // Like verify_otp.php: a lead only in the quote flow (with a title).
        leadId: (serviceTitle ?? '').isEmpty ? 0 : 1,
        message: 'Doğrulandı.',
        user: const AuthUser(id: 1, displayName: 'Siz', role: 'CUSTOMER'));
  }

  /// True when a "YYYY-MM-DD" birth date is at least 18 years before [today].
  static bool isAdultBirthDate(String birthDate, {DateTime? today}) {
    final DateTime? b = DateTime.tryParse(birthDate);
    if (b == null) return false;
    final DateTime now = today ?? DateTime.now();
    final DateTime eighteenth = DateTime(b.year + 18, b.month, b.day);
    return !eighteenth.isAfter(DateTime(now.year, now.month, now.day));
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
  Future<AuthUser> updateProfile(ProfileUpdate update) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final bool pro = update.professionTitle != null;
    return AuthUser(
      id: pro ? 2 : 1,
      displayName: update.fullName.trim(),
      role: pro ? 'MASTER' : 'CUSTOMER',
      handle: update.normalizedHandle.isNotEmpty
          ? '@${update.normalizedHandle}'
          : (pro ? '@demo.usta' : null),
      isVerifiedMaster: pro,
      city: update.city ?? '',
      district: update.district?.trim() ?? '',
      serviceDistricts: update.serviceDistricts ?? const [],
      hasWorkshopAddress: (update.workshopAddress ?? '').trim().isNotEmpty,
      workMode: update.workMode ?? 'ONSITE',
      warrantyMonths: update.warrantyMonths ?? 0,
      professionTitle: update.professionTitle?.trim() ?? '',
      bio: (update.bio ?? '').trim().isEmpty ? null : update.bio!.trim(),
    );
  }

  /// Same checks as includes/kyc.php; the demo customer becomes an
  /// unverified pro whose application waits for review.
  @override
  Future<AuthUser> becomePro(ProApplication application) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Map<String, String> errors = application.validate();
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first, statusCode: 400);
    }
    if (application.normalizedHandle == 'demo_usta') {
      throw ApiException('Bu kullanıcı adı alınmış.',
          statusCode: 409, errorCode: 'HANDLE_TAKEN');
    }
    return AuthUser(
      id: 1,
      displayName: application.fullName.trim(),
      role: 'MASTER',
      handle: '@${application.normalizedHandle}',
      isVerifiedMaster: false,
      city: application.city.trim(),
      district: application.serviceDistricts.firstOrNull ?? '',
      serviceDistricts: application.serviceDistricts,
      professionTitle: application.professionTitle.trim(),
      kycStatus: KycStatus.pending,
    );
  }

  @override
  Future<AuthUser> acceptTerms({String termsVersion = kLegalVersion}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (termsVersion != kLegalVersion) {
      throw ApiException(kConsentVersionMessage,
          statusCode: 400, errorCode: kErrorConsentRequired);
    }
    return const AuthUser(id: 1, displayName: 'Siz', role: 'CUSTOMER');
  }

  @override
  Future<void> signOut() async {}
}

final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiAuthRepository(api) : DemoAuthRepository();
});
