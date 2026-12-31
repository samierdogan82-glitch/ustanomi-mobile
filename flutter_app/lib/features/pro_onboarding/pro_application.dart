import '../../core/professions.dart';
import '../../core/areas.dart';
import 'tckn.dart';

/// KYC application state as me.php reports it (`kycStatus`).
abstract final class KycStatus {
  static const String none = 'NONE';
  static const String pending = 'PENDING_REVIEW';
  static const String approved = 'APPROVED';
  static const String rejected = 'REJECTED';

  /// Short Turkish label for the profile status card.
  static String label(String status) => switch (status) {
        pending => 'Bekliyor',
        approved => 'Onaylı',
        rejected => 'Reddedildi',
        _ => 'Başvuru yok',
      };
}

/// `uploaded_documents.doc_category` values a pro application may attach.
abstract final class KycDocumentCategory {
  static const String idCard = 'ID_CARD';
  static const String certificate = 'CERTIFICATE';
}

/// A document the applicant uploaded for the review (upload_document.php).
class KycDocument {
  const KycDocument(
      {required this.id, required this.category, required this.localPath});
  final int id;
  final String category;
  final String localPath;

  bool get isIdCard => category == KycDocumentCategory.idCard;
}

/// Most documents one application carries (includes/kyc.php KYC_MAX_DOCUMENTS).
const int kKycMaxDocuments = 5;

/// What the 3-step form collects (`me.php` action become_pro).
class ProApplication {
  const ProApplication({
    this.fullName = '',
    this.tckn = '',
    this.professionTitle = '',
    this.city = '',
    this.serviceDistricts = const [],
    this.handle = '',
    this.documents = const <KycDocument>[],
    this.escrowConsent = false,
  });

  final String fullName;
  final String tckn;
  final String professionTitle;
  final String city;
  final List<String> serviceDistricts;
  final String handle; // without '@'
  final List<KycDocument> documents;
  final bool escrowConsent;

  static final RegExp _handleRe = RegExp(r'^[a-z0-9_]{2,64}$');

  String get normalizedHandle =>
      handle.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();

  bool get hasIdCard => documents.any((KycDocument d) => d.isIdCard);

  ProApplication copyWith({
    String? fullName,
    String? tckn,
    String? professionTitle,
    String? city,
    List<String>? serviceDistricts,
    String? handle,
    List<KycDocument>? documents,
    bool? escrowConsent,
  }) =>
      ProApplication(
        fullName: fullName ?? this.fullName,
        tckn: tckn ?? this.tckn,
        professionTitle: professionTitle ?? this.professionTitle,
        city: city ?? this.city,
        serviceDistricts: serviceDistricts ?? this.serviceDistricts,
        handle: handle ?? this.handle,
        documents: documents ?? this.documents,
        escrowConsent: escrowConsent ?? this.escrowConsent,
      );

  /// Step 1 (identity): field -> message; mirrors includes/kyc.php.
  Map<String, String> validateIdentity() {
    final String name = fullName.trim();
    final String? t = tcknError(tckn);
    return <String, String>{
      if (name.length < 2 || name.length > 150)
        'fullName': 'Ad soyad 2-150 karakter olmalı.',
      if (t != null) 'tckn': t,
    };
  }

  /// Step 2 (profession / city / handle).
  Map<String, String> validateProfession() => <String, String>{
        if (professionTitle.trim().isEmpty)
          'professionTitle': 'Meslek başlığı gerekli.'
        else if (professionTitle.trim().length > 140)
          'professionTitle': 'Meslek başlığı en fazla 140 karakter olabilir.'
        else if (!isKnownProfession(professionTitle))
          'professionTitle': 'Listeden geçerli bir meslek seçin.',
        if (!kTurkeyCities.contains(city.trim())) 'city': 'Şehir seçin.',
        if (serviceDistricts.toSet().length != serviceDistricts.length ||
            serviceDistricts.length > 81 ||
            serviceDistricts.any((d) =>
                !RegExp(r"^(?:19 )?[\p{L}][\p{L} .'-]{1,79}$", unicode: true)
                    .hasMatch(d) ||
                (districtsOf(city).isNotEmpty &&
                    !districtsOf(city).contains(d))))
          'serviceDistricts': 'Hizmet ilçelerini kontrol et.',
        if (!_handleRe.hasMatch(normalizedHandle))
          'handle': 'Kullanıcı adı 2-64 karakter; harf, rakam ve alt çizgi.',
      };

  /// Step 3 (documents + consent).
  Map<String, String> validateDocuments() => <String, String>{
        if (documents.any((d) =>
                d.id <= 0 ||
                !{KycDocumentCategory.idCard, KycDocumentCategory.certificate}
                    .contains(d.category)) ||
            documents.map((d) => d.id).toSet().length != documents.length ||
            documents.where((d) => d.isIdCard).length > 1)
          'documentIds': 'Belgeleri kontrol et.',
        if (!hasIdCard) 'documentIds': 'Kimlik belgenizi yükleyin.',
        if (documents.length > kKycMaxDocuments)
          'documentIds': 'En fazla $kKycMaxDocuments belge eklenebilir.',
        if (!escrowConsent)
          'escrowConsent': 'KVKK metnini ve ödeme koşullarını onaylayın.',
      };

  Map<String, String> validate() => <String, String>{
        ...validateIdentity(),
        ...validateProfession(),
        ...validateDocuments(),
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'action': 'become_pro',
        'fullName': fullName.trim(),
        'tckn': normalizeTckn(tckn),
        'professionTitle': professionTitle.trim(),
        'city': city.trim(),
        if (serviceDistricts.isNotEmpty) 'serviceDistricts': serviceDistricts,
        'handle': normalizedHandle,
        'documentIds': documents.map((KycDocument d) => d.id).toList(),
        'escrowConsent': escrowConsent,
      };
}
