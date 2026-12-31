import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import 'profile_preview_screens.dart'
    show
        canAccessPersonalProfile088,
        canOpenCustomerProfile089,
        canOpenProDashboard090,
        kProfilePreviewCustomerPath,
        kProfilePreviewProPath;

const String kProfilePreviewVerificationPath = '/profile/preview/verification';
const String kProfilePreviewEditPath = '/profile/preview/edit';
const String kProfilePreviewServicesPath = '/profile/preview/services';

const String _kElifPhotoAsset = 'assets/brand/ustanomi_sample_elif.png';

String _authSessionKey094(AuthState auth) =>
    '${auth.step.name}|${auth.isLoggedIn}|${auth.isSuspended}|${auth.phone ?? ''}|${auth.user?.id ?? -1}|${auth.user?.role ?? ''}|${auth.user?.handle ?? ''}|${auth.user?.isPro ?? false}';

Widget? _profileEditNavBar(BuildContext context) {
  final GoRouter? router = GoRouter.maybeOf(context);
  if (router == null) return null;
  return FloatingNavBar(
    items: const <FloatingNavItem>[
      FloatingNavItem(
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
          label: 'Ana Sayfa'),
      FloatingNavItem(
          icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
      FloatingNavItem(
          icon: Icons.chat_bubble_outline_rounded,
          selectedIcon: Icons.chat_bubble_rounded,
          label: 'Gelen kutusu'),
      FloatingNavItem(
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          label: 'Profil'),
    ],
    selectedIndex: 3,
    onSelect: (int idx) {
      switch (idx) {
        case 0:
          router.go('/feed');
        case 1:
          router.go('/explore');
        case 2:
          router.go('/messages');
        case 3:
          router.go('/profile');
      }
    },
    onAction: () => showCreateSheet(context),
    actionTooltip: 'Oluştur',
  );
}

Widget _guardEditScaffold(
  BuildContext context, {
  required String title,
  required Key messageKey,
  required String emptyTitle,
  required String emptyMessage,
}) {
  final UstanomiColors c = context.colors;
  return Scaffold(
    backgroundColor: c.bgPrimary,
    appBar: AppBar(
      leading: backOrHome(context),
      backgroundColor: c.bgPrimary,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
    bottomNavigationBar: _profileEditNavBar(context),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(
          key: messageKey,
          icon: Icons.lock_outline_rounded,
          title: emptyTitle,
          message: emptyMessage,
        ),
      ),
    ),
  );
}

Future<String?> _showTextPromptDialog094(
  BuildContext context, {
  required String title,
  required String initialValue,
  required Key inputKey,
  required Key cancelKey,
  required Key applyKey,
  int maxLines = 1,
  TextInputType keyboardType = TextInputType.text,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext _) => _TextPromptDialog094(
      title: title,
      initialValue: initialValue,
      inputKey: inputKey,
      cancelKey: cancelKey,
      applyKey: applyKey,
      maxLines: maxLines,
      keyboardType: keyboardType,
    ),
  );
}

class _TextPromptDialog094 extends StatefulWidget {
  const _TextPromptDialog094({
    required this.title,
    required this.initialValue,
    required this.inputKey,
    required this.cancelKey,
    required this.applyKey,
    this.maxLines = 1,
    this.keyboardType = TextInputType.text,
  });

  final String title;
  final String initialValue;
  final Key inputKey;
  final Key cancelKey;
  final Key applyKey;
  final int maxLines;
  final TextInputType keyboardType;

  @override
  State<_TextPromptDialog094> createState() => _TextPromptDialog094State();
}

class _TextPromptDialog094State extends State<_TextPromptDialog094> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return AlertDialog(
      backgroundColor: c.bgPrimary,
      title: Text(widget.title,
          style: const TextStyle(fontWeight: FontWeight.w800)),
      content: TextField(
        key: widget.inputKey,
        controller: _ctrl,
        maxLines: widget.maxLines,
        keyboardType: widget.keyboardType,
        decoration: InputDecoration(labelText: widget.title),
      ),
      actions: <Widget>[
        TextButton(
          key: widget.cancelKey,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          key: widget.applyKey,
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('Uygula'),
        ),
      ],
    );
  }
}

/// 094 doğrulama kontrolleri: kimlik, meslek belgesi ve ödeme uygunluğu birbirinden bağımsızdır.
class VerificationStatus094Data {
  const VerificationStatus094Data({
    required this.proHeaderLabel,
    required this.identityVerified,
    required this.tradeDocReviewed,
    required this.payoutProfileReady,
  });

  final String proHeaderLabel;
  final bool identityVerified;
  final bool tradeDocReviewed;
  final bool payoutProfileReady;

  bool get allChecksComplete =>
      identityVerified && tradeDocReviewed && payoutProfileReady;
}

/// 094→055 geçiş kuralı: yalnız oturum açmış usta hesabına ve en az doğrulama ayrımı görünürken açılır.
bool canOpenProPanelFrom094(AuthState auth, VerificationStatus094Data data) =>
    canOpenProDashboard090(auth) &&
    data.identityVerified &&
    data.tradeDocReviewed &&
    data.payoutProfileReady;

/// 095 herkese açık profil alanı — ödeme (IBAN/hesap) ve kimlik belgeleri asla bu modele girmez.
class PublicProfile095Data {
  const PublicProfile095Data({
    required this.ownerUserId,
    required this.avatarAsset,
    required this.displayName,
    required this.handle,
    required this.location,
    required this.bio,
  });

  final int ownerUserId;
  final String avatarAsset;
  final String displayName;
  final String handle;
  final String location;
  final String bio;

  PublicProfile095Data copyWith({
    String? avatarAsset,
    String? displayName,
    String? handle,
    String? location,
    String? bio,
  }) =>
      PublicProfile095Data(
        ownerUserId: ownerUserId,
        avatarAsset: avatarAsset ?? this.avatarAsset,
        displayName: displayName ?? this.displayName,
        handle: handle ?? this.handle,
        location: location ?? this.location,
        bio: bio ?? this.bio,
      );
}

final RegExp _kIbanPattern = RegExp(
  r'(?:^|[^a-z0-9])tr[\s\u00A0\-]*\d{2}(?:[\s\u00A0\-]*\d){10,}(?=$|[^0-9])',
  caseSensitive: false,
);
final RegExp _kTcknPattern = RegExp(
  r'(?:^|[^0-9])\d(?:[\s\u00A0\-]?\d){10}(?=$|[^0-9])',
);
final RegExp _kPrivateDocKeyword = RegExp(
  r'\b('
  r'iban[a-z]*|'
  r'tckn[a-z]*|'
  r'tc\s*kimlik(?:\s*no|\s*numara[a-z]*)?|'
  r'vergi\s*(?:levha[a-z]*|no|numara[a-z]*|dairesi)|'
  r'nufus\s*cuzdan[a-z]*|'
  r'kimlik\s*(?:seri[a-z]*|no|numara[a-z]*|belge[a-z]*|karti?)|'
  r'ehliyet\s*(?:no|numara[a-z]*|belge[a-z]*)|'
  r'pasaport\s*(?:no|numara[a-z]*)|'
  r'hesap\s*(?:no|numara[a-z]*)'
  r')\b',
);

String _normalizeTurkishForPrivacy095(String raw) {
  final StringBuffer sb = StringBuffer();
  for (int i = 0; i < raw.length; i++) {
    switch (raw[i]) {
      case 'İ':
      case 'I':
      case 'ı':
      case 'i':
        sb.write('i');
      case 'Ğ':
      case 'ğ':
        sb.write('g');
      case 'Ü':
      case 'ü':
        sb.write('u');
      case 'Ş':
      case 'ş':
        sb.write('s');
      case 'Ö':
      case 'ö':
        sb.write('o');
      case 'Ç':
      case 'ç':
        sb.write('c');
      case '\u0307':
        break;
      default:
        sb.write(raw[i].toLowerCase());
    }
  }
  return sb.toString();
}

bool _hasPrivateLeakInField095(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  if (_kIbanPattern.hasMatch(trimmed) || _kTcknPattern.hasMatch(trimmed)) {
    return true;
  }
  final String normalizedKeywords = _normalizeTurkishForPrivacy095(trimmed)
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  if (normalizedKeywords.isEmpty) return false;
  return _kPrivateDocKeyword.hasMatch(normalizedKeywords);
}

/// 095 kuralı: herkese açık dört metin alanında IBAN (boşluklu/tireli dahil), 11 haneli TCKN veya kimlik/vergi/ödeme belgesi bilgisini tespit eder.
bool containsPrivateDocumentLeak095(PublicProfile095Data draft) {
  for (final String field in <String>[
    draft.displayName,
    draft.handle,
    draft.location,
    draft.bio,
  ]) {
    if (_hasPrivateLeakInField095(field)) return true;
  }
  return false;
}

/// 095 doğrulama: özel belge/ödeme sızıntısı varsa kaydetmeye izin vermez; yalnız herkese açık alanları döndürür.
PublicProfile095Data? validatePublicProfile095(PublicProfile095Data draft) {
  if (draft.displayName.trim().isEmpty ||
      draft.handle.trim().isEmpty ||
      containsPrivateDocumentLeak095(draft)) {
    return null;
  }
  return draft.copyWith(
    displayName: draft.displayName.trim(),
    handle: draft.handle.trim(),
    location: draft.location.trim(),
    bio: draft.bio.trim(),
  );
}

/// 097 fiyat birimi: fiyatın birim veya iş başına olduğu açıkça ayrılır.
enum PriceUnit097 {
  perJob('İş başına'),
  perUnit('Birim başına'),
  hourly('Saatlik');

  const PriceUnit097(this.label);
  final String label;
}

class ServicePriceItem097 {
  const ServicePriceItem097({
    required this.id,
    required this.serviceName,
    required this.amountTl,
    required this.unit,
    required this.showAsStartingPrice,
  });

  final String id;
  final String serviceName;
  final int amountTl;
  final PriceUnit097 unit;
  final bool showAsStartingPrice;

  String get formattedSubtitle {
    final String whole = '$amountTl';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write('.');
      out.write(whole[i]);
    }
    if (showAsStartingPrice &&
        unit == PriceUnit097.perJob &&
        amountTl >= 2000) {
      return '$out TL’den itibaren';
    }
    return showAsStartingPrice
        ? '$out TL’den itibaren · ${unit.label}'
        : '$out TL · ${unit.label}';
  }
}

class ProServices096Data {
  const ProServices096Data({
    required this.ownerUserId,
    required this.businessTitle,
    required this.professionScope,
    required this.serviceRegions,
    required this.workingHours,
    required this.priceItems,
  });

  final int ownerUserId;
  final String businessTitle;
  final String professionScope;
  final String serviceRegions;
  final String workingHours;
  final List<ServicePriceItem097> priceItems;

  ProServices096Data copyWith({
    String? businessTitle,
    String? professionScope,
    String? serviceRegions,
    String? workingHours,
    List<ServicePriceItem097>? priceItems,
  }) =>
      ProServices096Data(
        ownerUserId: ownerUserId,
        businessTitle: businessTitle ?? this.businessTitle,
        professionScope: professionScope ?? this.professionScope,
        serviceRegions: serviceRegions ?? this.serviceRegions,
        workingHours: workingHours ?? this.workingHours,
        priceItems: priceItems ?? this.priceItems,
      );
}

/// 096 kuralı: hizmet kapsamı (meslek + bölge + saatler) fiyat listesinden ayrı doğrulanır.
bool hasSeparateServiceScope096(ProServices096Data d) =>
    d.professionScope.trim().isNotEmpty &&
    d.serviceRegions.trim().isNotEmpty &&
    d.workingHours.trim().isNotEmpty;

VerificationStatus094Data? _resolve094(
  WidgetRef ref,
  VerificationStatus094Data? explicit,
) {
  if (explicit != null) return explicit;
  if (!ref.watch(localSampleMediaProvider)) return null;
  return const VerificationStatus094Data(
    proHeaderLabel: 'Emre Yılmaz · Usta hesabı',
    identityVerified: true,
    tradeDocReviewed: true,
    payoutProfileReady: true,
  );
}

PublicProfile095Data? _resolve095(
  WidgetRef ref,
  PublicProfile095Data? explicit,
  int ownerId,
) {
  if (explicit != null) return explicit;
  if (!ref.watch(localSampleMediaProvider)) return null;
  return PublicProfile095Data(
    ownerUserId: ownerId,
    avatarAsset: _kElifPhotoAsset,
    displayName: 'Elif Kaya',
    handle: '@elifkaya',
    location: 'Selçuklu',
    bio: 'Fotoğraf ve tasarım.',
  );
}

ProServices096Data? _resolve096(
  WidgetRef ref,
  ProServices096Data? explicit,
  int ownerId,
) {
  if (explicit != null) return explicit;
  if (!ref.watch(localSampleMediaProvider)) return null;
  return ProServices096Data(
    ownerUserId: ownerId,
    businessTitle: 'Yılmaz Ahşap',
    professionScope: 'Marangoz',
    serviceRegions: 'Selçuklu, Karatay',
    workingHours: '09.00 – 18.00',
    priceItems: const <ServicePriceItem097>[
      ServicePriceItem097(
        id: 'sp1',
        serviceName: 'Dolap montajı',
        amountTl: 2500,
        unit: PriceUnit097.perJob,
        showAsStartingPrice: true,
      ),
    ],
  );
}

/// 094: Doğrulama durumu — kimlik, belge ve ödeme uygunluğu ayrı kontrollerdir (`Panelimi aç → 055`).
class VerificationStatusPreview094Screen extends ConsumerWidget {
  const VerificationStatusPreview094Screen({
    super.key,
    this.data,
    this.onOpenPanel,
  });

  final VerificationStatus094Data? data;
  final VoidCallback? onOpenPanel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    final GoRouter? router = GoRouter.maybeOf(context);

    if (!canAccessPersonalProfile088(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Doğrulama durumu',
        messageKey: const Key('verify-094-guest-guard'),
        emptyTitle: 'Doğrulama için giriş gerekir.',
        emptyMessage:
            'Hesap doğrulama kontrolleri yalnızca oturum sahibine gösterilir.',
      );
    }
    if (!canOpenProDashboard090(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Doğrulama durumu',
        messageKey: const Key('verify-094-role-guard'),
        emptyTitle: 'Usta doğrulama alanı.',
        emptyMessage:
            'Meslek belgesi ve ödeme uygunluğu yalnızca usta hesabında görüntülenir.',
      );
    }

    final VerificationStatus094Data? resolved = _resolve094(ref, data);
    if (resolved == null) {
      return _guardEditScaffold(
        context,
        title: 'Doğrulama durumu',
        messageKey: const Key('verify-094-empty-data'),
        emptyTitle: 'Önizleme verisi bulunamadı.',
        emptyMessage:
            'Yerel örnek modu kapalıyken demo doğrulama durumu gösterilmez.',
      );
    }

    final bool canOpenPanel = canOpenProPanelFrom094(auth, resolved);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Doğrulama durumu',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('verify-094-info-btn'),
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Kimlik, meslek belgesi ve ödeme profili üç ayrı kontrol adımıdır.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _profileEditNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double rowMinH = tall ? 84.0 : 54.0;

          Widget checkRow({
            required Key key,
            required bool ok,
            required String label,
            String? pendingLabel,
            bool showChevron = false,
            VoidCallback? onTap,
          }) {
            return ConstrainedBox(
              constraints: BoxConstraints(minHeight: rowMinH),
              child: Center(
                child: ListTile(
                  key: key,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  leading: Icon(
                    ok ? Icons.check_circle : Icons.hourglass_top_rounded,
                    color: ok ? const Color(0xFF1C7C45) : c.textMuted,
                    size: 24,
                  ),
                  title: Text(
                    ok ? label : (pendingLabel ?? label),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: showChevron
                      ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
                      : null,
                  onTap: onTap,
                ),
              ),
            );
          }

          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, tall ? 14 : 6, 16, 12),
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: tall ? 88 : 68,
                        height: tall ? 88 : 68,
                        decoration: BoxDecoration(
                          color: resolved.allChecksComplete
                              ? const Color(0xFFDCF2E6)
                              : c.bgElevated,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          resolved.allChecksComplete
                              ? Icons.check_rounded
                              : Icons.pending_outlined,
                          size: tall ? 40 : 32,
                          color: resolved.allChecksComplete
                              ? const Color(0xFF1C7C45)
                              : c.amberText,
                        ),
                      ),
                    ),
                    SizedBox(height: tall ? 20 : 12),
                    Text(
                      resolved.proHeaderLabel,
                      key: const Key('verify-094-header-label'),
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: tall ? 16 : 10),
                    Material(
                      color: c.bgSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: BorderSide(color: c.borderSubtle),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          checkRow(
                            key: const Key('verify-094-identity-row'),
                            ok: resolved.identityVerified,
                            label: 'Kimlik onaylandı',
                            pendingLabel: 'Kimlik onayı bekleniyor',
                          ),
                          Divider(height: 1, indent: 56, color: c.borderSubtle),
                          checkRow(
                            key: const Key('verify-094-trade-row'),
                            ok: resolved.tradeDocReviewed,
                            label: 'Meslek belgesi incelendi',
                            pendingLabel: 'Meslek belgesi incelemede',
                          ),
                          Divider(height: 1, indent: 56, color: c.borderSubtle),
                          checkRow(
                            key: const Key('verify-094-payout-row'),
                            ok: resolved.payoutProfileReady,
                            label: 'Ödeme profili kayıtlı',
                            pendingLabel: 'Ödeme profili eksik',
                            showChevron: true,
                            onTap: () => ScaffoldMessenger.maybeOf(context)
                                ?.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Ödeme profili uygunluğu kimlik kontrolünden ayrıdır.',
                                ),
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: c.borderSubtle),
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: rowMinH),
                            child: Center(
                              child: ListTile(
                                key: const Key('verify-094-scope-row'),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 18, vertical: 6),
                                leading: Icon(Icons.info_outline_rounded,
                                    color: c.textMuted, size: 22),
                                title: const Text(
                                  'Rozetin kapsamı',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  'İşçilik garantisi anlamına gelmez.',
                                  style: TextStyle(
                                      color: c.textMuted, fontSize: 13),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('verify-094-open-panel-cta'),
                    onPressed: canOpenPanel
                        ? () {
                            if (onOpenPanel != null) {
                              onOpenPanel!();
                            } else {
                              router?.push('/requests?tab=pro');
                            }
                          }
                        : () =>
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(
                                key: Key('verify-094-incomplete-notice'),
                                content: Text(
                                  'Kimlik, meslek belgesi ve ödeme profili ayrı ayrı tamamlanmadan panel açılmaz.',
                                ),
                              ),
                            ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      backgroundColor: canOpenPanel ? c.cta : c.bgElevated,
                      foregroundColor: canOpenPanel ? c.onCta : c.textMuted,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    child: const Text('Panelimi aç'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 095: Profili düzenle — ödeme veya kimlik belgeleri herkese açık alana gelmez (`Kaydet → 089`).
class EditProfilePreview095Screen extends ConsumerStatefulWidget {
  const EditProfilePreview095Screen({
    super.key,
    this.initialData,
    this.onSaved,
  });

  final PublicProfile095Data? initialData;
  final ValueChanged<PublicProfile095Data>? onSaved;

  @override
  ConsumerState<EditProfilePreview095Screen> createState() =>
      _EditProfilePreview095ScreenState();
}

class _EditProfilePreview095ScreenState
    extends ConsumerState<EditProfilePreview095Screen> {
  PublicProfile095Data? _draft;
  String? _lastSessionKey;
  String? _validationError;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    final GoRouter? router = GoRouter.maybeOf(context);
    final String sessionKey = _authSessionKey094(auth);

    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (prev != null &&
          _authSessionKey094(prev) != _authSessionKey094(next)) {
        // Hesap değişince kaydedilmemiş taslak sıfırlanır; diğer hesaba taşınmaz.
        setState(() {
          _draft = null;
          _validationError = null;
          _lastSessionKey = _authSessionKey094(next);
        });
      }
    });

    if (_lastSessionKey != null && _lastSessionKey != sessionKey) {
      _draft = null;
      _validationError = null;
    }
    _lastSessionKey = sessionKey;

    if (!canAccessPersonalProfile088(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Profili düzenle',
        messageKey: const Key('edit-095-guest-guard'),
        emptyTitle: 'Düzenleme için giriş gerekir.',
        emptyMessage: 'Misafirler profil düzenleyemez.',
      );
    }
    if (!canOpenCustomerProfile089(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Profili düzenle',
        messageKey: const Key('edit-095-role-guard'),
        emptyTitle: 'Müşteri profili düzenleme.',
        emptyMessage:
            'Bu ekran müşteri görünür bilgilerini düzenlemek içindir.',
      );
    }

    final int viewerId = auth.user!.id;
    final PublicProfile095Data? resolved =
        _resolve095(ref, widget.initialData, viewerId);
    if (resolved == null || resolved.ownerUserId != viewerId) {
      return _guardEditScaffold(
        context,
        title: 'Profili düzenle',
        messageKey: const Key('edit-095-owner-guard'),
        emptyTitle: 'Önizleme verisi erişilemez.',
        emptyMessage: 'Yalnız kendi görünür profiliniz düzenlenebilir.',
      );
    }

    final PublicProfile095Data active = _draft ?? resolved;

    Future<void> editField(
      String label,
      String currentValue,
      ValueChanged<String> onApply, {
      int maxLines = 1,
    }) async {
      final String? nextVal = await _showTextPromptDialog094(
        context,
        title: label,
        initialValue: currentValue,
        inputKey: Key('edit-095-dialog-input-$label'),
        cancelKey: const Key('edit-095-dialog-cancel'),
        applyKey: const Key('edit-095-dialog-apply'),
        maxLines: maxLines,
      );
      if (nextVal == null || !mounted) return;
      if (_authSessionKey094(ref.read(authControllerProvider)) != sessionKey) {
        return;
      }
      setState(() {
        _validationError = null;
        onApply(nextVal);
      });
    }

    Widget fieldCard({
      required Key key,
      required Widget leading,
      required String label,
      required String value,
      bool showChevron = false,
      required VoidCallback onTap,
    }) {
      return Material(
        color: c.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          dense: MediaQuery.sizeOf(context).height < 720,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: MediaQuery.sizeOf(context).height >= 720 ? 8 : 2,
          ),
          leading: leading,
          title: Text(
            label,
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              value,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          trailing: showChevron
              ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
              : null,
          onTap: onTap,
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('edit-095-back-cancel'),
          tooltip: 'Vazgeç',
          icon: Icon(Icons.arrow_back, color: c.textPrimary),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              router?.go(kProfilePreviewCustomerPath);
            }
          },
        ),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Profili düzenle',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('edit-095-info-btn'),
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Ödeme veya kimlik belgeleri herkese açık alana gelmez.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _profileEditNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double gap = tall ? 12.0 : 6.0;
          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, tall ? 8 : 4, 16, 12),
                  children: <Widget>[
                    Text(
                      'Görünür bilgilerini kontrol et.',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    SizedBox(height: tall ? 16 : 10),
                    fieldCard(
                      key: const Key('edit-095-photo-card'),
                      leading: CircleAvatar(
                        radius: 20,
                        backgroundImage: AssetImage(active.avatarAsset),
                        backgroundColor: c.bgElevated,
                      ),
                      label: 'Profil fotoğrafı',
                      value: 'Değiştir',
                      showChevron: true,
                      onTap: () =>
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Temsili önizleme: fotoğraf seçimi sunucuya yükleme yapmaz.',
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: gap),
                    fieldCard(
                      key: const Key('edit-095-name-card'),
                      leading: Icon(Icons.edit_outlined, color: c.textMuted),
                      label: 'Ad soyad',
                      value: active.displayName,
                      onTap: () => editField(
                        'Ad soyad',
                        active.displayName,
                        (String v) => _draft = active.copyWith(displayName: v),
                      ),
                    ),
                    SizedBox(height: gap),
                    fieldCard(
                      key: const Key('edit-095-handle-card'),
                      leading: Icon(Icons.person_outline_rounded,
                          color: c.textMuted),
                      label: 'Kullanıcı adı',
                      value: active.handle,
                      onTap: () => editField(
                        'Kullanıcı adı',
                        active.handle,
                        (String v) => _draft = active.copyWith(handle: v),
                      ),
                    ),
                    SizedBox(height: gap),
                    fieldCard(
                      key: const Key('edit-095-location-card'),
                      leading:
                          Icon(Icons.location_on_outlined, color: c.textMuted),
                      label: 'Konum',
                      value: active.location,
                      showChevron: true,
                      onTap: () => editField(
                        'Konum',
                        active.location,
                        (String v) => _draft = active.copyWith(location: v),
                      ),
                    ),
                    SizedBox(height: gap),
                    fieldCard(
                      key: const Key('edit-095-bio-card'),
                      leading:
                          Icon(Icons.description_outlined, color: c.textMuted),
                      label: 'Hakkımda',
                      value: active.bio,
                      onTap: () => editField(
                        'Hakkımda',
                        active.bio,
                        (String v) => _draft = active.copyWith(bio: v),
                        maxLines: 2,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_validationError != null) ...<Widget>[
                      Text(
                        _validationError!,
                        key: const Key('edit-095-privacy-error'),
                        style: TextStyle(
                          color: c.accentCoral,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('edit-095-save-cta'),
                        onPressed: () {
                          final PublicProfile095Data? validated =
                              validatePublicProfile095(active);
                          if (validated == null) {
                            setState(() {
                              _validationError = containsPrivateDocumentLeak095(
                                      active)
                                  ? 'Ödeme veya kimlik belgesi bilgisi herkese açık profil alanına eklenemez.'
                                  : 'Ad soyad ve kullanıcı adı boş bırakılamaz.';
                            });
                            return;
                          }
                          if (widget.onSaved != null) {
                            widget.onSaved!(validated);
                          } else if (router != null) {
                            router.go(kProfilePreviewCustomerPath);
                          }
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: c.cta,
                          foregroundColor: c.onCta,
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        child: const Text('Kaydet'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 096: Hizmetleri düzenle — ustanın hizmet kapsamı fiyat bilgisinden ayrı açıklanır (`Kaydet → 090`, `+ → 097`).
class EditServicesPreview096Screen extends ConsumerStatefulWidget {
  const EditServicesPreview096Screen({
    super.key,
    this.initialData,
    this.onSaved,
  });

  final ProServices096Data? initialData;
  final ValueChanged<ProServices096Data>? onSaved;

  @override
  ConsumerState<EditServicesPreview096Screen> createState() =>
      _EditServicesPreview096ScreenState();
}

class _EditServicesPreview096ScreenState
    extends ConsumerState<EditServicesPreview096Screen> {
  ProServices096Data? _draft;
  String? _lastSessionKey;
  final ValueNotifier<int> _sessionEpoch = ValueNotifier<int>(0);
  String? _validationError;

  @override
  void dispose() {
    _sessionEpoch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    final GoRouter? router = GoRouter.maybeOf(context);
    final String sessionKey = _authSessionKey094(auth);

    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (prev != null &&
          _authSessionKey094(prev) != _authSessionKey094(next)) {
        _sessionEpoch.value = _sessionEpoch.value + 1;
        setState(() {
          _draft = null;
          _validationError = null;
          _lastSessionKey = _authSessionKey094(next);
        });
      }
    });

    if (_lastSessionKey != null && _lastSessionKey != sessionKey) {
      _draft = null;
      _validationError = null;
    }
    _lastSessionKey = sessionKey;

    if (!canAccessPersonalProfile088(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Hizmetleri düzenle',
        messageKey: const Key('services-096-guest-guard'),
        emptyTitle: 'Hizmet düzenleme için giriş gerekir.',
        emptyMessage: 'Misafirler usta hizmetlerini düzenleyemez.',
      );
    }
    if (!canOpenProDashboard090(auth)) {
      return _guardEditScaffold(
        context,
        title: 'Hizmetleri düzenle',
        messageKey: const Key('services-096-role-guard'),
        emptyTitle: 'Yalnız usta hesabı erişebilir.',
        emptyMessage:
            'Hizmet kapsamı ve fiyat kalemleri usta hesabına özeldir.',
      );
    }

    final int viewerId = auth.user!.id;
    final ProServices096Data? resolved =
        _resolve096(ref, widget.initialData, viewerId);
    if (resolved == null || resolved.ownerUserId != viewerId) {
      return _guardEditScaffold(
        context,
        title: 'Hizmetleri düzenle',
        messageKey: const Key('services-096-owner-guard'),
        emptyTitle: 'Önizleme verisi bulunamadı.',
        emptyMessage: 'Yalnız kendi hizmet kapsamınız düzenlenebilir.',
      );
    }

    final ProServices096Data active = _draft ?? resolved;

    Future<void> editScopeField(
      String label,
      String currentVal,
      ValueChanged<String> onApply,
    ) async {
      final String? updatedVal = await _showTextPromptDialog094(
        context,
        title: label,
        initialValue: currentVal,
        inputKey: Key('services-096-dialog-input-$label'),
        cancelKey: const Key('services-096-dialog-cancel'),
        applyKey: const Key('services-096-dialog-apply'),
      );
      if (updatedVal == null || !mounted) return;
      if (_authSessionKey094(ref.read(authControllerProvider)) != sessionKey) {
        return;
      }
      setState(() {
        _validationError = null;
        onApply(updatedVal);
      });
    }

    Future<void> openAddPriceItem() async {
      final int capturedEpoch = _sessionEpoch.value;
      final ServicePriceItem097? added = await showPriceItem097Sheet(
        context,
        auth: ref.read(authControllerProvider),
        sessionEpoch: _sessionEpoch,
        expectedEpoch: capturedEpoch,
      );
      if (added == null || !mounted) return;
      if (_sessionEpoch.value != capturedEpoch ||
          _authSessionKey094(ref.read(authControllerProvider)) != sessionKey) {
        return;
      }
      setState(() {
        _validationError = null;
        _draft = active.copyWith(
          priceItems: <ServicePriceItem097>[...active.priceItems, added],
        );
      });
    }

    Widget infoCard({
      required Key key,
      required IconData icon,
      required String label,
      required String value,
      bool showChevron = false,
      VoidCallback? onTap,
    }) {
      return Material(
        color: c.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          dense: MediaQuery.sizeOf(context).height < 720,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: MediaQuery.sizeOf(context).height >= 720 ? 8 : 2,
          ),
          leading: Icon(icon, color: c.textMuted),
          title: Text(
            label,
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              value,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          trailing: showChevron
              ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
              : null,
          onTap: onTap,
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('services-096-back-cancel'),
          tooltip: 'Vazgeç',
          icon: Icon(Icons.arrow_back, color: c.textPrimary),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              router?.go(kProfilePreviewProPath);
            }
          },
        ),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Hizmetleri düzenle',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('services-096-info-btn'),
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Ustanın hizmet kapsamı fiyat kalemlerinden ayrı tanımlanır.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _profileEditNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double gap = tall ? 12.0 : 6.0;
          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, tall ? 8 : 4, 16, 12),
                  children: <Widget>[
                    Text(
                      active.businessTitle,
                      key: const Key('services-096-business-title'),
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    SizedBox(height: tall ? 16 : 10),
                    infoCard(
                      key: const Key('services-096-profession-card'),
                      icon: Icons.build_outlined,
                      label: 'Meslek',
                      value: active.professionScope,
                      showChevron: true,
                      onTap: () => editScopeField(
                        'Meslek kapsamı',
                        active.professionScope,
                        (String v) =>
                            _draft = active.copyWith(professionScope: v),
                      ),
                    ),
                    SizedBox(height: gap),
                    infoCard(
                      key: const Key('services-096-regions-card'),
                      icon: Icons.location_on_outlined,
                      label: 'Hizmet bölgeleri',
                      value: active.serviceRegions,
                      showChevron: true,
                      onTap: () => editScopeField(
                        'Hizmet bölgeleri',
                        active.serviceRegions,
                        (String v) =>
                            _draft = active.copyWith(serviceRegions: v),
                      ),
                    ),
                    SizedBox(height: gap),
                    infoCard(
                      key: const Key('services-096-hours-card'),
                      icon: Icons.access_time_rounded,
                      label: 'Çalışma saatleri',
                      value: active.workingHours,
                      onTap: () => editScopeField(
                        'Çalışma saatleri',
                        active.workingHours,
                        (String v) => _draft = active.copyWith(workingHours: v),
                      ),
                    ),
                    for (final ServicePriceItem097 item
                        in active.priceItems) ...<Widget>[
                      SizedBox(height: gap),
                      infoCard(
                        key: Key('services-096-price-${item.id}'),
                        icon: Icons.credit_card_outlined,
                        label: item.serviceName,
                        value: item.formattedSubtitle,
                        showChevron: true,
                        onTap: () =>
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          SnackBar(
                            content: Text(
                              '${item.serviceName}: ${item.formattedSubtitle}',
                            ),
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: gap),
                    Material(
                      color: c.bgSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: c.borderSubtle),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const Key('services-096-add-price-row'),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        leading: Icon(Icons.add_rounded, color: c.textMuted),
                        title: const Text(
                          'Fiyat kalemi ekle',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: openAddPriceItem,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (_validationError != null) ...<Widget>[
                      Text(
                        _validationError!,
                        key: const Key('services-096-validation-error'),
                        style: TextStyle(
                          color: c.accentCoral,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('services-096-save-cta'),
                        onPressed: () {
                          if (!hasSeparateServiceScope096(active)) {
                            setState(() {
                              _validationError =
                                  'Meslek kapsamı, hizmet bölgeleri ve çalışma saatleri boş bırakılamaz.';
                            });
                            return;
                          }
                          if (widget.onSaved != null) {
                            widget.onSaved!(active);
                          } else if (router != null) {
                            router.go(kProfilePreviewProPath);
                          }
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: c.cta,
                          foregroundColor: c.onCta,
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        child: const Text('Kaydet'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 097 tam TL tutar doğrulaması: yalnız pozitif tam TL (`2500`) veya üçlü nokta grubunu (`2.500`) kabul eder;
/// küsurat (`99,99`, `99.99`), eksi (`-250`) ve bozuk grupları (`1.25.0`, `2..500`, `0`) reddeder.
int? parseWholeTlAmount097(String raw) {
  final String s = raw
      .trim()
      .replaceFirst(RegExp(r'\s*(?:tl|₺)$', caseSensitive: false), '')
      .trim();
  if (s.isEmpty) return null;
  final bool validPlain = RegExp(r'^[1-9]\d*$').hasMatch(s);
  final bool validGrouped = RegExp(r'^[1-9]\d{0,2}(?:\.\d{3})+$').hasMatch(s);
  if (!validPlain && !validGrouped) return null;
  final int? parsed = int.tryParse(s.replaceAll('.', ''));
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

/// 097: Fiyat kalemi — fiyatın birim veya iş başına olduğu anlaşılır (`Hizmetlere ekle → 096`).
Future<ServicePriceItem097?> showPriceItem097Sheet(
  BuildContext context, {
  required AuthState auth,
  ValueListenable<int>? sessionEpoch,
  int? expectedEpoch,
  ServicePriceItem097? initialItem,
}) async {
  final int targetEpoch = expectedEpoch ?? sessionEpoch?.value ?? 0;
  if (sessionEpoch != null && sessionEpoch.value != targetEpoch) return null;
  if (!canOpenProDashboard090(auth)) return null;

  final ServicePriceItem097? res =
      await showModalBottomSheet<ServicePriceItem097>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext _) => _PriceItem097SheetBody(
      initialAuth: auth,
      sessionEpoch: sessionEpoch,
      expectedEpoch: targetEpoch,
      initialItem: initialItem ??
          const ServicePriceItem097(
            id: 'sp_hinge',
            serviceName: 'Menteşe ayarı',
            amountTl: 650,
            unit: PriceUnit097.perJob,
            showAsStartingPrice: true,
          ),
    ),
  );
  if (sessionEpoch != null && sessionEpoch.value != targetEpoch) return null;
  return res;
}

class _PriceItem097SheetBody extends ConsumerStatefulWidget {
  const _PriceItem097SheetBody({
    required this.initialAuth,
    required this.expectedEpoch,
    required this.initialItem,
    this.sessionEpoch,
  });

  final AuthState initialAuth;
  final int expectedEpoch;
  final ServicePriceItem097 initialItem;
  final ValueListenable<int>? sessionEpoch;

  @override
  ConsumerState<_PriceItem097SheetBody> createState() =>
      _PriceItem097SheetBodyState();
}

class _PriceItem097SheetBodyState
    extends ConsumerState<_PriceItem097SheetBody> {
  late final String _initialSessionKey;
  ModalRoute<dynamic>? _route;
  bool _invalidated = false;
  late String _serviceName;
  int? _amountTl;
  String? _invalidAmountDraft;
  late PriceUnit097 _unit;
  late bool _showAsStartingPrice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialSessionKey = _authSessionKey094(widget.initialAuth);
    _serviceName = widget.initialItem.serviceName;
    _amountTl = widget.initialItem.amountTl;
    _unit = widget.initialItem.unit;
    _showAsStartingPrice = widget.initialItem.showAsStartingPrice;
    widget.sessionEpoch?.addListener(_onEpochChanged);
    if (widget.sessionEpoch != null &&
        widget.sessionEpoch!.value != widget.expectedEpoch) {
      _invalidated = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    if (_invalidated) _dismissRoute();
  }

  @override
  void dispose() {
    widget.sessionEpoch?.removeListener(_onEpochChanged);
    super.dispose();
  }

  void _onEpochChanged() {
    if (widget.sessionEpoch != null &&
        widget.sessionEpoch!.value != widget.expectedEpoch) {
      _invalidateAndClose();
    }
  }

  void _invalidateAndClose() {
    _invalidated = true;
    _dismissRoute();
  }

  void _dismissRoute() {
    final ModalRoute<dynamic>? route = _route;
    if (route == null || !route.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!route.isActive) return;
      final NavigatorState? nav = route.navigator;
      if (nav == null) return;
      if (route.isCurrent) {
        nav.pop(null);
      } else {
        nav.removeRoute(route);
      }
    });
  }

  Future<void> _editTextOrAmount({required bool numeric}) async {
    final String? val = await _showTextPromptDialog094(
      context,
      title: numeric ? 'Tutar (TL)' : 'Hizmet adı',
      initialValue: numeric
          ? (_amountTl != null ? '$_amountTl' : (_invalidAmountDraft ?? ''))
          : _serviceName,
      inputKey:
          Key(numeric ? 'price-097-amount-input' : 'price-097-name-input'),
      cancelKey: const Key('price-097-dialog-cancel'),
      applyKey: const Key('price-097-dialog-apply'),
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
    );
    if (val == null || !mounted || _invalidated) return;
    setState(() {
      if (numeric) {
        final int? parsed = parseWholeTlAmount097(val);
        if (parsed != null) {
          _amountTl = parsed;
          _invalidAmountDraft = null;
          _error = null;
        } else {
          // Eski tutarla eklemeyi engelle: geçersiz girişte mevcut geçerli tutarı temizle.
          _amountTl = null;
          _invalidAmountDraft = val.trim().isEmpty ? '(boş)' : val.trim();
          _error =
              'Geçerli bir tam TL tutarı girin (ör. 2500 veya 2.500); küsurat, eksi veya bozuk grup kabul edilmez.';
        }
      } else {
        _error = null;
        _serviceName = val.trim();
      }
    });
  }

  void _cycleUnit() {
    setState(() {
      final int nextIdx =
          (PriceUnit097.values.indexOf(_unit) + 1) % PriceUnit097.values.length;
      _unit = PriceUnit097.values[nextIdx];
    });
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (_authSessionKey094(next) != _initialSessionKey ||
          (prev != null &&
              _authSessionKey094(prev) != _authSessionKey094(next))) {
        _invalidateAndClose();
      }
    });
    final AuthState liveAuth = ref.watch(authControllerProvider);
    final bool stale = _invalidated ||
        (widget.sessionEpoch != null &&
            widget.sessionEpoch!.value != widget.expectedEpoch) ||
        _authSessionKey094(liveAuth) != _initialSessionKey;
    if (stale) _invalidateAndClose();

    final double vh = MediaQuery.sizeOf(context).height;
    final bool tall = vh >= 720;
    final double minSheetH = (vh * 0.62).clamp(0.0, vh * 0.78);
    final double rowPad = tall ? 8.0 : 4.0;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: minSheetH,
          maxHeight: vh * 0.79,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            key: const Key('price-097-sheet-surface'),
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'Fiyat kalemi',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Başlangıç fiyatını ve birimi belirt.',
                        style: TextStyle(color: c.textMuted, fontSize: 13.5),
                      ),
                      SizedBox(height: tall ? 18 : 10),
                      ListTile(
                        key: const Key('price-097-name-row'),
                        contentPadding: EdgeInsets.symmetric(vertical: rowPad),
                        leading: Icon(Icons.edit_outlined, color: c.amberText),
                        title: const Text('Hizmet adı',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(_serviceName,
                            style: TextStyle(color: c.textMuted)),
                        onTap: () => _editTextOrAmount(numeric: false),
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        key: const Key('price-097-amount-row'),
                        contentPadding: EdgeInsets.symmetric(vertical: rowPad),
                        leading: Icon(Icons.credit_card_outlined,
                            color: c.amberText),
                        title: const Text('Tutar',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          _amountTl != null
                              ? '$_amountTl TL'
                              : 'Geçersiz tutar (${_invalidAmountDraft ?? '-'})',
                          style: TextStyle(
                            color:
                                _amountTl != null ? c.textMuted : c.accentCoral,
                          ),
                        ),
                        onTap: () => _editTextOrAmount(numeric: true),
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        key: const Key('price-097-unit-row'),
                        contentPadding: EdgeInsets.symmetric(vertical: rowPad),
                        leading: Icon(Icons.build_outlined, color: c.amberText),
                        title: const Text('Birim',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(_unit.label,
                            style: TextStyle(color: c.textMuted)),
                        onTap: _cycleUnit,
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        key: const Key('price-097-starting-toggle'),
                        contentPadding: EdgeInsets.symmetric(vertical: rowPad),
                        leading: Icon(
                          _showAsStartingPrice
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked_rounded,
                          color: _showAsStartingPrice
                              ? const Color(0xFF1C7C45)
                              : c.textMuted,
                        ),
                        title: const Text('Başlangıç fiyatı olarak göster',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        onTap: () => setState(
                            () => _showAsStartingPrice = !_showAsStartingPrice),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  key: const Key('price-097-error'),
                  style: TextStyle(
                    color: c.accentCoral,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('price-097-add-cta'),
                onPressed: () {
                  final AuthState curAuth = ref.read(authControllerProvider);
                  if (_invalidated ||
                      (widget.sessionEpoch != null &&
                          widget.sessionEpoch!.value != widget.expectedEpoch) ||
                      _authSessionKey094(curAuth) != _initialSessionKey ||
                      !canOpenProDashboard090(curAuth)) {
                    Navigator.of(context).pop(null);
                    return;
                  }
                  if (_serviceName.trim().isEmpty ||
                      _amountTl == null ||
                      _amountTl! <= 0) {
                    setState(() => _error ??=
                        'Hizmet adı ve geçerli tam TL tutarı gereklidir.');
                    return;
                  }
                  Navigator.of(context).pop(
                    ServicePriceItem097(
                      id: 'sp_${DateTime.now().microsecondsSinceEpoch}',
                      serviceName: _serviceName.trim(),
                      amountTl: _amountTl!,
                      unit: _unit,
                      showAsStartingPrice: _showAsStartingPrice,
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Hizmetlere ekle'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
