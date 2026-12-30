import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network/api_client.dart';

const String kFeatureFlagsPath = String.fromEnvironment(
  'USTANOMI_FEATURE_FLAGS_PATH',
  defaultValue: '/api/feature_flags.php',
);

/// Hard-closed flags that MUST stay `false` even if server payload sets true (UC-G-01 §9.1).
const Set<String> kHardClosedFeatureFlagKeys = <String>{
  'otomatik_iptal_bedeli',
  'kosullu_iptal_masrafi',
};

/// Risky capabilities that MUST stay closed whenever missing, malformed, or
/// when the server cannot be reached (TG-01 / UC-G-01 fail-closed contract).
const Set<String> kRiskyFeatureFlagKeys = <String>{
  'gercek_odeme',
  'otomatik_aktarim',
  'otomatik_iptal_bedeli',
  'kosullu_iptal_masrafi',
  'asamali_odeme_test',
  'sablon_motoru',
  'canli_yayin',
  'hediye_jeton',
  'magaza_urun',
  'goruntulu_gorusme',
};

/// Server-backed feature flags with fail-closed defaults matching
/// `includes/feature-flags.php`.
class FeatureFlags {
  const FeatureFlags({
    required this.values,
  });

  final Map<String, bool> values;

  /// Safe fallback when offline / demo / server error: every risky key off,
  /// existing social & core marketplace capabilities kept active.
  static const FeatureFlags safeDefaults = FeatureFlags(
    values: <String, bool>{
      'gercek_odeme': false,
      'otomatik_aktarim': false,
      'otomatik_iptal_bedeli': false,
      'kosullu_iptal_masrafi': false,
      'asamali_odeme_test': false,
      'sablon_motoru': false,
      'canli_yayin': false,
      'hediye_jeton': false,
      'magaza_urun': false,
      'goruntulu_gorusme': false,
      'kisisel_akis': true,
      'takipci_sayisi': true,
      'begeni': true,
      'tepki': true,
      'acik_yorum': true,
      'magaza_hizmet_paketi': true,
      'kaydet': true,
      'paylas': true,
      'is_videosu': true,
    },
  );

  /// Unknown keys and hard-closed constants always fail closed (`false`).
  bool isEnabled(String key) =>
      !kHardClosedFeatureFlagKeys.contains(key) && values[key] == true;

  factory FeatureFlags.fromJson(Map<Object?, Object?> raw) {
    final Object? nested = raw['flags'];
    final Map<Object?, Object?> src =
        nested is Map<Object?, Object?> ? nested : raw;
    final Map<String, bool> out = Map<String, bool>.of(safeDefaults.values);
    for (final String key in out.keys.toList(growable: false)) {
      if (kHardClosedFeatureFlagKeys.contains(key)) {
        out[key] = false;
        continue;
      }
      final Object? v = src[key];
      if (v is bool) {
        out[key] = v;
      } else if (kRiskyFeatureFlagKeys.contains(key)) {
        out[key] = false;
      }
    }
    return FeatureFlags(
      values: Map<String, bool>.unmodifiable(out),
    );
  }
}

abstract interface class FeatureFlagsRepository {
  Future<FeatureFlags> fetch();
}

class ApiFeatureFlagsRepository implements FeatureFlagsRepository {
  ApiFeatureFlagsRepository(this._api);
  final ApiClient _api;

  @override
  Future<FeatureFlags> fetch() async {
    if (!_api.isConfigured) return FeatureFlags.safeDefaults;
    try {
      final Object? r = await _api.get(kFeatureFlagsPath);
      if (r is Map<Object?, Object?>) {
        return FeatureFlags.fromJson(r.cast<String, Object?>());
      }
      return FeatureFlags.safeDefaults;
    } on Object {
      // Unreachable or failing server: risky flags stay closed.
      return FeatureFlags.safeDefaults;
    }
  }
}

final Provider<FeatureFlagsRepository> featureFlagsRepositoryProvider =
    Provider<FeatureFlagsRepository>(
  (Ref ref) => ApiFeatureFlagsRepository(ref.watch(apiClientProvider)),
);

final FutureProvider<FeatureFlags> featureFlagsProvider =
    FutureProvider<FeatureFlags>(
  (Ref ref) => ref.watch(featureFlagsRepositoryProvider).fetch(),
);
