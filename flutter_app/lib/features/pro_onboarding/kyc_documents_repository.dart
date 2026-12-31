import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/network/api_client.dart';
import 'pro_application.dart';

/// `upload_document.php` with `doc_category=ID_CARD|CERTIFICATE`; the row id
/// comes back and is sent in `documentIds` of me.php become_pro.
const String kKycUploadPath = String.fromEnvironment(
    'USTANOMI_UPLOAD_DOCUMENT_PATH',
    defaultValue: '/api/upload_document.php');

abstract interface class KycDocumentsRepository {
  /// Uploads one document of [category]; returns it with the server id.
  Future<KycDocument> upload(String category, String filePath,
      {void Function(double progress)? onProgress});
}

class ApiKycDocumentsRepository implements KycDocumentsRepository {
  ApiKycDocumentsRepository(this._api);
  final ApiClient _api;

  @override
  Future<KycDocument> upload(String category, String filePath,
      {void Function(double progress)? onProgress}) async {
    if (!{KycDocumentCategory.idCard, KycDocumentCategory.certificate}
            .contains(category) ||
        filePath.trim().isEmpty) {
      throw ApiException('Belge türü veya dosya geçersiz.');
    }
    final Object? r = await _api.upload(
      kKycUploadPath,
      fileField: 'document',
      filePath: filePath,
      fields: <String, Object?>{'doc_category': category},
      onProgress: onProgress,
    );
    final int id = r is Map && r['success'] == true
        ? int.tryParse('${r['id'] ?? ''}') ?? 0
        : 0;
    if (id <= 0 || id > 9007199254740991) {
      throw ApiException('Belge yüklenemedi.');
    }
    return KycDocument(id: id, category: category, localPath: '');
  }
}

/// Offline stand-in: documents get increasing ids, nothing leaves the device.
class DemoKycDocumentsRepository implements KycDocumentsRepository {
  int _nextId = 100;

  @override
  Future<KycDocument> upload(String category, String filePath,
      {void Function(double progress)? onProgress}) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    onProgress?.call(1);
    return KycDocument(id: _nextId++, category: category, localPath: '');
  }
}

final Provider<KycDocumentsRepository> kycDocumentsRepositoryProvider =
    Provider<KycDocumentsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiKycDocumentsRepository(api)
      : DemoKycDocumentsRepository();
});

/// Picks one photo (gallery) for a KYC document; overridable in tests.
typedef KycDocumentPicker = Future<String?> Function();

final Provider<KycDocumentPicker> kycDocumentPickerProvider =
    Provider<KycDocumentPicker>((Ref ref) {
  return () async {
    final XFile? f = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 2000, imageQuality: 90);
    return f?.path;
  };
});
