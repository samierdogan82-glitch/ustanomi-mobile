import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';

const String kReportPath = String.fromEnvironment('USTANOMI_REPORT_PATH',
    defaultValue: '/api/report_content.php');

/// Reasons accepted by `moderation_reports.reason_code`, with the text users see.
const Map<String, String> kReportReasons = <String, String>{
  'OFF_PLATFORM_PAYMENT': 'Uygulama dışında ödeme istiyor',
  'FRAUD': 'Dolandırıcılık / sahte uzman',
  'INAPPROPRIATE': 'Uygunsuz içerik',
  'ABUSE': 'Hakaret veya taciz',
  'SPAM': 'Spam / reklam',
  'OTHER': 'Diğer',
};

/// Target types the app can report; mirrors USTANOMI_REPORTABLE_TYPES in
/// includes/content-report.php (a subset of moderation_reports.target_type).
const Set<String> kReportableTypes = <String>{
  'TALENT_POST',
  'PROFILE',
  'COMMENT',
  'STORY',
  'DM_MESSAGE',
};

abstract interface class ReportRepository {
  /// Sends the report; returns the message to show the user.
  Future<String> report({
    required String targetType,
    required String targetId,
    required String reasonCode,
    String details = '',
  });
}

class ApiReportRepository implements ReportRepository {
  ApiReportRepository(this._api);
  final ApiClient _api;

  @override
  Future<String> report({
    required String targetType,
    required String targetId,
    required String reasonCode,
    String details = '',
  }) async {
    final int? id = int.tryParse(targetId);
    if (id == null) throw ApiException('Bu içerik şikâyet edilemez.');
    final Object? r = await _api.post(kReportPath, <String, Object?>{
      'targetType': targetType,
      'targetId': id,
      'reasonCode': reasonCode,
      'details': details.trim(),
    });
    return r is Map && r['message'] is String
        ? r['message'] as String
        : 'Şikâyetiniz iletildi.';
  }
}

class DemoReportRepository implements ReportRepository {
  final List<String> sent = <String>[];

  @override
  Future<String> report({
    required String targetType,
    required String targetId,
    required String reasonCode,
    String details = '',
  }) async {
    if (!kReportableTypes.contains(targetType)) {
      throw ApiException('Bu içerik türü şikâyet edilemez.');
    }
    sent.add('$targetType:$targetId:$reasonCode');
    return 'Teşekkürler, şikâyetiniz moderasyon ekibine iletildi.';
  }
}

final Provider<ReportRepository> reportRepositoryProvider =
    Provider<ReportRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiReportRepository(api) : DemoReportRepository();
});
