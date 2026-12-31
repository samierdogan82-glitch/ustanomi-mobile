import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';

const String kReportPath = String.fromEnvironment('USTANOMI_REPORT_PATH',
    defaultValue: '/api/report_content.php');

/// Reasons accepted by `moderation_reports.reason_code`, with the text users see.
const Map<String, String> kReportReasons = <String, String>{
  'INAPPROPRIATE': 'İzinsiz fotoğraf veya video',
  'FRAUD': 'Yanıltıcı bilgi veya dolandırıcılık',
  'ABUSE': 'Taciz ya da uygunsuz içerik',
  'OFF_PLATFORM_PAYMENT': 'Uygulama dışında ödeme istiyor',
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
  'JOB_REVIEW',
};

const kReportStatusPath = String.fromEnvironment('USTANOMI_REPORT_STATUS_PATH',
    defaultValue: '/api/report_status.php');

enum ReportState {
  pending('İnceleme sırasında.'),
  actionTaken('İnceleme tamamlandı. İşlem yapıldı.'),
  noAction('İnceleme tamamlandı. İşlem yapılmadı.');

  const ReportState(this.label);
  final String label;
}

class Receipt {
  const Receipt(this.number, {this.duplicate = false, this.demo = false});
  final String number;
  final bool duplicate;
  final bool demo;

  static String normalize(String value) {
    final text = value.trim().toUpperCase();
    final number = text.startsWith('BG-') ? text : 'BG-$text';
    if (!RegExp(r'^BG-[1-9][0-9]{0,15}$').hasMatch(number) ||
        int.parse(number.substring(3)) > 9007199254740991) {
      throw ApiException('Geçerli bir bildirim numarası gir.');
    }
    return number;
  }
}

abstract interface class ReportRepository {
  Future<ReportState> lookup(String number);
  Future<Receipt> report({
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
  Future<Receipt> report({
    required String targetType,
    required String targetId,
    required String reasonCode,
    String details = '',
  }) async {
    final int? id = int.tryParse(targetId);
    if (id == null ||
        id < 1 ||
        id > 9007199254740991 ||
        !kReportableTypes.contains(targetType)) {
      throw ApiException('Bu içerik şikâyet edilemez.');
    }
    final Object? r = await _api.post(kReportPath, <String, Object?>{
      'targetType': targetType,
      'targetId': id,
      'reasonCode': reasonCode,
      'details': details.trim(),
    });
    if (r is! Map || r['status'] != 'ok' || r['reportId'] is! int) {
      throw ApiException('Bildirim numarası alınamadı.');
    }
    return Receipt(Receipt.normalize(r['reportId'].toString()),
        duplicate: r['duplicate'] == true);
  }

  @override
  Future<ReportState> lookup(String number) async {
    final canonical = Receipt.normalize(number);
    final result = await _api.post(kReportStatusPath, {'number': canonical});
    if (result is! Map ||
        result['status'] != 'ok' ||
        result['number'] != canonical) {
      throw ApiException('Bildirim doğrulanamadı.');
    }
    return switch (result['state']) {
      'PENDING' => ReportState.pending,
      'ACTION_TAKEN' => ReportState.actionTaken,
      'NO_ACTION' => ReportState.noAction,
      _ => throw ApiException('Durum alınamadı.'),
    };
  }
}

class DemoReportRepository implements ReportRepository {
  final List<String> sent = <String>[];

  @override
  Future<Receipt> report({
    required String targetType,
    required String targetId,
    required String reasonCode,
    String details = '',
  }) async {
    if (!kReportableTypes.contains(targetType)) {
      throw ApiException('Bu içerik türü şikâyet edilemez.');
    }
    final key = '$targetType:$targetId:';
    final existing = sent.indexWhere((s) => s.startsWith(key));
    if (existing >= 0) {
      return Receipt('BG-${existing + 1}', demo: true, duplicate: true);
    }
    sent.add('$key$reasonCode');
    return Receipt('BG-${sent.length}', demo: true);
  }

  @override
  Future<ReportState> lookup(String number) async {
    if (int.parse(Receipt.normalize(number).substring(3)) > sent.length) {
      throw ApiException('Örnek kayıt bulunamadı.', statusCode: 404);
    }
    return ReportState.pending;
  }
}

final Provider<ReportRepository> reportRepositoryProvider =
    Provider<ReportRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured ? ApiReportRepository(api) : DemoReportRepository();
});
