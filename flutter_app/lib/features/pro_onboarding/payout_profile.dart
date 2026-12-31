import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import 'tckn.dart';

/// `pro_payout_profile.php`: GET the masked profile, POST an upsert.
const String kPayoutProfilePath = String.fromEnvironment(
    'USTANOMI_PAYOUT_PROFILE_PATH',
    defaultValue: '/api/pro_payout_profile.php');

/// `pro_offers.php` answers 409 with this code while the pro has no READY or
/// ACTIVE payout profile; the offer screen then points at `/profile/payout`.
const String kErrorPayoutProfileRequired = 'PAYOUT_PROFILE_REQUIRED';

/// `pro_payout_profiles.status` values.
abstract final class PayoutStatus {
  static const String draft = 'DRAFT';
  static const String ready = 'READY';
  static const String providerPending = 'PROVIDER_PENDING';
  static const String active = 'ACTIVE';
  static const String rejected = 'REJECTED';

  static bool isReady(String status) => status == ready || status == active;

  static String label(String status) => switch (status) {
        ready || active => 'Hazır',
        providerPending => 'Onay bekliyor',
        rejected => 'Reddedildi',
        _ => 'Eksik',
      };
}

/// What the server returns: masked data only, never the IBAN or the tax id.
class PayoutProfile {
  const PayoutProfile({
    required this.legalName,
    required this.ibanMasked,
    required this.ibanLast4,
    this.provider = 'NONE',
    this.status = PayoutStatus.ready,
  });

  final String legalName;
  final String ibanMasked;
  final String ibanLast4;
  final String provider;
  final String status;

  bool get isReady => PayoutStatus.isReady(status);

  factory PayoutProfile.fromJson(Map<String, Object?> j) => PayoutProfile(
        legalName: '${j['legalName'] ?? ''}',
        ibanMasked: '${j['ibanMasked'] ?? ''}',
        ibanLast4: '${j['ibanLast4'] ?? ''}',
        provider: '${j['provider'] ?? 'NONE'}',
        status: '${j['status'] ?? PayoutStatus.draft}',
      );
}

/// Form values; `validate` mirrors includes/payout.php validate_payout_payload.
class PayoutProfileDraft {
  const PayoutProfileDraft({
    required this.legalName,
    required this.taxId,
    required this.iban,
  });

  final String legalName;
  final String taxId;
  final String iban;

  static const int minName = 3;
  static const int maxName = 150;

  String get normalizedName => legalName.trim().replaceAll(RegExp(r'\s+'), ' ');
  String get normalizedTaxId => taxId.replaceAll(RegExp(r'\s+'), '');
  String get normalizedIban =>
      iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  /// 'TCKN' (11 digits, checksum) or 'VKN' (10 digits, GİB check digit, same
  /// as the server's validate_vkn); null when neither.
  String? get taxIdKind {
    final String d = normalizedTaxId;
    if (!RegExp(r'^[0-9]{10,11}$').hasMatch(d)) return null;
    if (UstanomiDomain.validateTurkishVkn(d)) return 'VKN';
    return isValidTckn(d) ? 'TCKN' : null;
  }

  Map<String, String> validate() {
    final Map<String, String> errors = <String, String>{};
    final int len = normalizedName.length;
    if (len < minName) {
      errors['legalName'] =
          'Ad soyad veya unvan en az $minName karakter olmalı.';
    } else if (len > maxName) {
      errors['legalName'] =
          'Ad soyad veya unvan en fazla $maxName karakter olabilir.';
    }
    if (taxIdKind == null) {
      errors['taxId'] =
          'Geçerli bir T.C. Kimlik No (11 hane) veya Vergi No (10 hane) girin.';
    }
    if (!UstanomiDomain.validateTurkishIban(normalizedIban)) {
      errors['iban'] =
          'Geçerli bir TR IBAN girin (TR ile başlayan 26 karakter).';
    }
    return errors;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'legalName': normalizedName,
        'taxId': normalizedTaxId,
        'iban': normalizedIban,
      };

  /// TR33 + stars + last four, like the server's mask_iban.
  static String maskIban(String raw) {
    final String s = raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (s.length <= 8) return '*' * s.length;
    return '${s.substring(0, 4)}${'*' * (s.length - 8)}'
        '${s.substring(s.length - 4)}';
  }
}

/// A READY sample for demos and tests (published example IBAN, masked).
const PayoutProfile kDemoReadyPayoutProfile = PayoutProfile(
  legalName: 'Uzman Demo',
  ibanMasked: 'TR33******************1326',
  ibanLast4: '1326',
);

abstract interface class PayoutProfileRepository {
  /// The signed-in pro's profile, or null when none was saved yet.
  Future<PayoutProfile?> load();

  /// Creates or replaces the profile; returns it masked.
  Future<PayoutProfile> save(PayoutProfileDraft draft);
}

class ApiPayoutProfileRepository implements PayoutProfileRepository {
  ApiPayoutProfileRepository(this._api);
  final ApiClient _api;

  static PayoutProfile? _parse(Object? r) {
    final invalid = ApiException('Ödeme hesabı doğrulanamadı.');
    if (r is! Map || r['status'] != 'ok' || !r.containsKey('profile')) {
      throw invalid;
    }
    final p = r['profile'];
    if (p == null) return null;
    if (p is! Map<String, Object?> || p['legalName'] is! String) throw invalid;
    final result = PayoutProfile.fromJson(p);
    if (p['ibanMasked'] is! String ||
        p['ibanLast4'] is! String ||
        (p.containsKey('ready') && p['ready'] != result.isReady) ||
        result.legalName.trim().isEmpty ||
        !RegExp(r'^TR[0-9]{2}\*{18}[0-9]{4}$').hasMatch(result.ibanMasked) ||
        result.ibanLast4 != result.ibanMasked.substring(22) ||
        !const {
          PayoutStatus.draft,
          PayoutStatus.providerPending,
          PayoutStatus.ready,
          PayoutStatus.active,
          PayoutStatus.rejected
        }.contains(p['status'])) {
      throw invalid;
    }
    return result;
  }

  @override
  Future<PayoutProfile?> load() async =>
      _parse(await _api.get(kPayoutProfilePath));

  @override
  Future<PayoutProfile> save(PayoutProfileDraft draft) async {
    if (draft.validate().isNotEmpty) {
      throw ApiException('Ödeme bilgilerini kontrol et.',
          errorCode: 'VALIDATION_ERROR');
    }
    final PayoutProfile? p =
        _parse(await _api.post(kPayoutProfilePath, draft.toJson()));
    if (p == null ||
        p.legalName != draft.normalizedName ||
        p.ibanMasked != PayoutProfileDraft.maskIban(draft.normalizedIban)) {
      throw ApiException('Ödeme bilgileri kaydedilemedi.');
    }
    return p;
  }
}

/// Offline stand-in: keeps one masked profile in memory. Starts empty so the
/// demo pro walks the real flow (offer -> gate -> payout form -> offer).
class DemoPayoutProfileRepository implements PayoutProfileRepository {
  DemoPayoutProfileRepository({PayoutProfile? initial}) : _current = initial;

  PayoutProfile? _current;

  /// Synchronous view for the demo offer gate.
  PayoutProfile? get current => _current;
  bool get isReady => _current?.isReady ?? false;

  @override
  Future<PayoutProfile?> load() async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return _current;
  }

  @override
  Future<PayoutProfile> save(PayoutProfileDraft draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final Map<String, String> errors = draft.validate();
    if (errors.isNotEmpty) {
      throw ApiException(errors.values.first,
          statusCode: 400, errorCode: 'VALIDATION_ERROR');
    }
    final String iban = draft.normalizedIban;
    return _current = PayoutProfile(
      legalName: draft.normalizedName,
      ibanMasked: PayoutProfileDraft.maskIban(iban),
      ibanLast4: iban.substring(iban.length - 4),
    );
  }
}

final Provider<PayoutProfileRepository> payoutProfileRepositoryProvider =
    Provider<PayoutProfileRepository>((Ref ref) {
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiPayoutProfileRepository(api)
      : DemoPayoutProfileRepository();
});

/// The pro's payout profile (null = not saved yet); invalidated after a save.
final FutureProvider<PayoutProfile?> payoutProfileProvider =
    FutureProvider<PayoutProfile?>((Ref ref) {
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return ref.watch(payoutProfileRepositoryProvider).load();
});
