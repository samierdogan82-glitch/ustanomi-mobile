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
import '../jobs/job_models.dart';
import 'settings_preview_screens.dart' show kSettingsPreviewPath;

const String kProfilePreviewGuestPath = '/profile/preview/guest';
const String kProfilePreviewCustomerPath = '/profile/preview/customer';
const String kProfilePreviewProPath = '/profile/preview/pro';
const String kProfilePreviewPostsPath = '/profile/preview/posts';

const String _kHeroMarangozAsset = 'assets/brand/ustanomi_hero_marangoz.png';
const String _kElifPhotoAsset = 'assets/brand/ustanomi_sample_elif.png';
const String _kEmrePhotoAsset = 'assets/brand/ustanomi_sample_emre_2.png';
const String _kEmreAltAsset = 'assets/brand/ustanomi_sample_emre_3.png';
const String _kDolapPhotoAsset = 'assets/brand/ustanomi_sample_dolap.png';

/// Misafir giriş sınırı: misafir yalnız keşif/hukuk sayfalarına geçer; kişisel alan için oturum gerekir.
bool canAccessPersonalProfile088(AuthState auth) =>
    auth.isLoggedIn && auth.user != null && !auth.isSuspended;

/// Müşteri/usta ayrımı (089): müşteri görünümü yalnızca usta olmayan oturumlarda açılır.
bool canOpenCustomerProfile089(AuthState auth) =>
    canAccessPersonalProfile088(auth) && !auth.user!.isPro;

/// Müşteri/usta ayrımı (090): usta yönetim profili yalnız usta hesabında açılır.
bool canOpenProDashboard090(AuthState auth) =>
    canAccessPersonalProfile088(auth) && auth.user!.isPro;

/// Taslak gizliliği (091): yayınlanmamış taslaklar yalnız içerik sahibine görünür.
bool canViewDrafts091({
  required AuthState auth,
  required int ownerUserId,
}) =>
    canAccessPersonalProfile088(auth) && auth.user!.id == ownerUserId;

/// Yalnız gönderi sahibi paylaşımını yönetebilir/silebilir (092–093).
bool canManagePost092({
  required AuthState auth,
  required SyntheticProfilePost post,
}) =>
    canAccessPersonalProfile088(auth) &&
    auth.user!.isPro &&
    auth.user!.id == post.ownerUserId;

/// Yalnız sahibi kendi gönderisini yerel sentetik listeden kaldırabilir; bağlı iş kaydı her zaman korunur.
ProfilePreviewArgs? removePostLocally093({
  required AuthState auth,
  required ProfilePreviewArgs current,
  required String postId,
}) {
  final SyntheticProfilePost? match = current.posts
      .cast<SyntheticProfilePost?>()
      .firstWhere((SyntheticProfilePost? p) => p?.id == postId,
          orElse: () => null);
  if (match == null || !canManagePost092(auth: auth, post: match)) {
    return null;
  }
  return current.copyWith(
    posts: current.posts
        .where((SyntheticProfilePost p) => p.id != postId)
        .toList(),
    totalPostsCount:
        current.totalPostsCount > 0 ? current.totalPostsCount - 1 : 0,
    lastRemovedJobCode: match.linkedJobCode,
  );
}

class SyntheticProfilePost {
  const SyntheticProfilePost({
    required this.id,
    required this.ownerUserId,
    required this.title,
    required this.captionSummary,
    required this.likesCount,
    required this.viewsCount,
    required this.assetPath,
    required this.linkedJobCode,
  });

  final String id;
  final int ownerUserId;
  final String title;
  final String captionSummary;
  final int likesCount;
  final int viewsCount;
  final String assetPath;
  final String linkedJobCode;
}

class ProfilePreviewArgs {
  const ProfilePreviewArgs({
    required this.customerUserId,
    required this.customerName,
    required this.customerHandle,
    required this.customerSubtitle,
    required this.proUserId,
    required this.proName,
    required this.proHandle,
    required this.proSubtitle,
    required this.totalPostsCount,
    required this.draftsCount,
    required this.posts,
    required this.preservedJobs,
    this.lastRemovedJobCode,
  });

  final int customerUserId;
  final String customerName;
  final String customerHandle;
  final String customerSubtitle;
  final int proUserId;
  final String proName;
  final String proHandle;
  final String proSubtitle;
  final int totalPostsCount;
  final int draftsCount;
  final List<SyntheticProfilePost> posts;
  final List<EscrowJob> preservedJobs;
  final String? lastRemovedJobCode;

  ProfilePreviewArgs copyWith({
    int? totalPostsCount,
    int? draftsCount,
    List<SyntheticProfilePost>? posts,
    List<EscrowJob>? preservedJobs,
    String? lastRemovedJobCode,
  }) =>
      ProfilePreviewArgs(
        customerUserId: customerUserId,
        customerName: customerName,
        customerHandle: customerHandle,
        customerSubtitle: customerSubtitle,
        proUserId: proUserId,
        proName: proName,
        proHandle: proHandle,
        proSubtitle: proSubtitle,
        totalPostsCount: totalPostsCount ?? this.totalPostsCount,
        draftsCount: draftsCount ?? this.draftsCount,
        posts: posts ?? this.posts,
        preservedJobs: preservedJobs ?? this.preservedJobs,
        lastRemovedJobCode: lastRemovedJobCode ?? this.lastRemovedJobCode,
      );
}

ProfilePreviewArgs? _resolveProfileArgs(
  WidgetRef ref,
  ProfilePreviewArgs? explicit,
) {
  if (explicit != null) return explicit;
  final bool localSample = ref.watch(localSampleMediaProvider);
  if (!localSample) return null;
  return const ProfilePreviewArgs(
    customerUserId: 1,
    customerName: 'Elif Kaya',
    customerHandle: '@elifkaya',
    customerSubtitle: 'Müşteri hesabı · Selçuklu',
    proUserId: 2,
    proName: 'Emre Yılmaz',
    proHandle: '@emreyilmaz',
    proSubtitle: 'Usta hesabı · Marangoz',
    totalPostsCount: 12,
    draftsCount: 2,
    posts: <SyntheticProfilePost>[
      SyntheticProfilePost(
        id: 'p1',
        ownerUserId: 2,
        title: 'Dolap montajı',
        captionSummary: 'Dolap kapakları',
        likesCount: 412,
        viewsCount: 141,
        assetPath: _kDolapPhotoAsset,
        linkedJobCode: 'US-2048',
      ),
      SyntheticProfilePost(
        id: 'p2',
        ownerUserId: 2,
        title: 'Kapak ayarı',
        captionSummary: 'Menteşe ve ayar',
        likesCount: 198,
        viewsCount: 312,
        assetPath: _kHeroMarangozAsset,
        linkedJobCode: 'US-2047',
      ),
      SyntheticProfilePost(
        id: 'p3',
        ownerUserId: 2,
        title: 'Özel ölçü raf',
        captionSummary: 'Ölçü ve kurulum',
        likesCount: 264,
        viewsCount: 483,
        assetPath: _kEmrePhotoAsset,
        linkedJobCode: 'US-2046',
      ),
      SyntheticProfilePost(
        id: 'p4',
        ownerUserId: 2,
        title: 'Mutfak kabin ayarı',
        captionSummary: 'Kabin sabitleme',
        likesCount: 310,
        viewsCount: 654,
        assetPath: _kHeroMarangozAsset,
        linkedJobCode: 'US-2045',
      ),
      SyntheticProfilePost(
        id: 'p5',
        ownerUserId: 2,
        title: 'Üç kapaklı dolap',
        captionSummary: 'Teslim sonrası kontrol',
        likesCount: 389,
        viewsCount: 825,
        assetPath: _kDolapPhotoAsset,
        linkedJobCode: 'US-2044',
      ),
      SyntheticProfilePost(
        id: 'p6',
        ownerUserId: 2,
        title: 'Marangoz atölyesi',
        captionSummary: 'Atölye kesim hazırlığı',
        likesCount: 511,
        viewsCount: 996,
        assetPath: _kEmreAltAsset,
        linkedJobCode: 'US-2043',
      ),
    ],
    preservedJobs: <EscrowJob>[
      EscrowJob(
        id: 2048,
        requestCode: 'US-2048',
        customerId: 1,
        masterId: 2,
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        title: 'Dolap montajı',
        description: 'Üç kapağın montajı ve menteşe ayarı.',
        amountKurus: 250000,
        escrowStatus: 'COMPLETED',
        paymentReference: 'US-2048',
        proName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
        customerName: 'Elif Kaya',
      ),
    ],
  );
}

Widget? _profileNavBar(BuildContext context) {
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

Widget _groupedCard(
  UstanomiColors c,
  List<Widget> rows, {
  Key? key,
}) {
  return Material(
    key: key,
    color: c.bgSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: BorderSide(color: c.borderSubtle),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < rows.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, indent: 56, color: c.borderSubtle),
          rows[i],
        ],
      ],
    ),
  );
}

Widget _menuRow({
  Key? key,
  required UstanomiColors c,
  required IconData icon,
  Color? iconColor,
  required String title,
  Color? titleColor,
  double minHeight = 56,
  required VoidCallback? onTap,
}) {
  return ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight),
    child: Center(
      child: ListTile(
        key: key,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        leading: Icon(icon, color: iconColor ?? c.textMuted, size: 22),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: titleColor ?? c.textPrimary,
          ),
        ),
        trailing:
            Icon(Icons.chevron_right_rounded, color: c.textMuted, size: 22),
        onTap: onTap,
      ),
    ),
  );
}

Widget _bottomPrimaryCta({
  required Key key,
  required UstanomiColors c,
  required String label,
  required VoidCallback onPressed,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: key,
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: c.cta,
          foregroundColor: c.onCta,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        child: Text(label),
      ),
    ),
  );
}

Widget _verifiedBlueBadge() => const Padding(
      padding: EdgeInsets.only(left: 6),
      child: Icon(
        Icons.verified_rounded,
        size: 19,
        color: Color(0xFF1E88E5),
      ),
    );

Widget _guardScaffold(
  BuildContext context, {
  required String title,
  required Key messageKey,
  required String emptyTitle,
  required String emptyMessage,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final UstanomiColors c = context.colors;
  return Scaffold(
    backgroundColor: c.bgPrimary,
    appBar: AppBar(
      leading: backOrHome(context),
      backgroundColor: c.bgPrimary,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
    bottomNavigationBar: _profileNavBar(context),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EmptyState(
              key: messageKey,
              icon: Icons.lock_outline_rounded,
              title: emptyTitle,
              message: emptyMessage,
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('profile-preview-guard-cta'),
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                ),
                child: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 088: Misafir profili — misafir gezinebilir; kişisel işlemde giriş gerekir (`Giriş yap → 002`).
class GuestProfilePreview088Screen extends ConsumerWidget {
  const GuestProfilePreview088Screen({
    super.key,
    this.showLocalPhoto = true,
    this.onContinueExplore,
    this.onOpenPrivacy,
    this.onSignIn,
  });

  final bool showLocalPhoto;
  final VoidCallback? onContinueExplore;
  final VoidCallback? onOpenPrivacy;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final GoRouter? router = GoRouter.maybeOf(context);
    final bool hasPhoto = showLocalPhoto && ref.watch(localSampleMediaProvider);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('profile-088-back-btn'),
          tooltip: 'Geri',
          icon: Icon(Icons.arrow_back, color: c.textPrimary),
          onPressed: () {
            final NavigatorState nav = Navigator.of(context);
            if (nav.canPop()) {
              nav.pop();
            } else {
              router?.go('/feed');
            }
          },
        ),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Misafir profili',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('profile-088-info-btn'),
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Misafir keşfetmeye devam edebilir. Teklif kaydetme ve mesajlaşma için giriş gerekir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _profileNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double topPad = tall ? 12.0 : 4.0;
          final double photoMaxH = tall ? 282.0 : 170.0;
          final double rowMinH = tall ? 91.0 : 54.0;
          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, topPad, 16, 12),
                  children: <Widget>[
                    if (hasPhoto)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: photoMaxH),
                          child: AspectRatio(
                            aspectRatio: tall ? 1.27 : 16 / 10.4,
                            child: Image.asset(
                              _kHeroMarangozAsset,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -0.35),
                              errorBuilder: (_, __, ___) => Container(
                                color: c.bgElevated,
                                child: Icon(Icons.handyman_outlined,
                                    size: 48, color: c.amberText),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        height: photoMaxH,
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: c.borderSubtle),
                        ),
                        child: Center(
                          child: Icon(Icons.person_outline_rounded,
                              size: 56, color: c.amberText),
                        ),
                      ),
                    SizedBox(height: tall ? 18 : 14),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: tall ? 72.0 : 0.0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Tekliflerini kaydetmek ve mesajlarını görmek için giriş yap.',
                          key: const Key('profile-088-headline'),
                          style: TextStyle(
                            fontSize: tall ? 19 : 20,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: tall ? 18 : 12),
                    _groupedCard(
                      c,
                      <Widget>[
                        _menuRow(
                          key: const Key('profile-088-explore-row'),
                          c: c,
                          icon: Icons.search_rounded,
                          title: 'Keşfetmeye devam et',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onContinueExplore != null) {
                              onContinueExplore!();
                            } else if (router != null) {
                              router.go('/explore');
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-088-privacy-row'),
                          c: c,
                          icon: Icons.description_outlined,
                          title: 'Gizlilik ve kullanım',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenPrivacy != null) {
                              onOpenPrivacy!();
                            } else if (router != null) {
                              router.push('/legal/privacy');
                            } else {
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Temsili önizleme: gizlilik ve kullanım koşulları yerel ekrandan açılır.',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                      key: const Key('profile-088-card'),
                    ),
                  ],
                ),
              ),
              _bottomPrimaryCta(
                key: const Key('profile-088-login-cta'),
                c: c,
                label: 'Giriş yap',
                onPressed: () {
                  if (onSignIn != null) {
                    onSignIn!();
                  } else if (router != null) {
                    router.push('/login');
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 089: Elif Kaya (Müşteri profili) — iş kayıtlarını ve usta başvurusunu içerir (`Usta ol → 126`).
class CustomerProfilePreview089Screen extends ConsumerWidget {
  const CustomerProfilePreview089Screen({
    super.key,
    this.args,
    this.onOpenRequests,
    this.onOpenJobs,
    this.onOpenSettings,
    this.onBecomePro,
  });

  final ProfilePreviewArgs? args;
  final VoidCallback? onOpenRequests;
  final VoidCallback? onOpenJobs;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onBecomePro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    final GoRouter? router = GoRouter.maybeOf(context);
    final ProfilePreviewArgs? data = _resolveProfileArgs(ref, args);

    if (!canAccessPersonalProfile088(auth)) {
      return _guardScaffold(
        context,
        title: 'Müşteri profili',
        messageKey: const Key('profile-089-guest-guard'),
        emptyTitle: 'Kişisel profil için giriş gerekir.',
        emptyMessage:
            'Misafir keşfetmeye devam edebilir; talepler ve iş kayıtları için giriş yapın.',
        actionLabel: 'Giriş yap',
        onAction: () => router?.push('/login'),
      );
    }
    if (!canOpenCustomerProfile089(auth)) {
      return _guardScaffold(
        context,
        title: 'Müşteri profili',
        messageKey: const Key('profile-089-role-guard'),
        emptyTitle: 'Müşteri hesabı görünümü.',
        emptyMessage:
            'Bu ekran müşteri hesabı akışı içindir; usta hesabı Usta profilini kullanır.',
      );
    }
    if (data == null) {
      return _guardScaffold(
        context,
        title: 'Müşteri profili',
        messageKey: const Key('profile-089-empty-data'),
        emptyTitle: 'Önizleme verisi bulunamadı.',
        emptyMessage:
            'Yerel örnek modu kapalıyken demo müşteri profili gösterilmez.',
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: Text(
          data.customerHandle,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('profile-089-settings-icon'),
            tooltip: 'Ayarlar',
            icon: Icon(Icons.settings_outlined, color: c.textPrimary),
            onPressed: () {
              if (onOpenSettings != null) {
                onOpenSettings!();
              } else {
                router?.push(kSettingsPreviewPath);
              }
            },
          ),
        ],
      ),
      bottomNavigationBar: _profileNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double topPad = tall ? 18.0 : 6.0;
          final double avatarSize = tall ? 86.0 : 62.0;
          final double headerGap = tall ? 28.0 : 12.0;
          final double rowMinH = tall ? 90.0 : 54.0;
          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, topPad, 16, 12),
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 4),
                      child: Row(
                        children: <Widget>[
                          ClipOval(
                            child: Image.asset(
                              _kElifPhotoAsset,
                              width: avatarSize,
                              height: avatarSize,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -0.2),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        data.customerName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    _verifiedBlueBadge(),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  data.customerSubtitle,
                                  style: TextStyle(
                                      color: c.textMuted, fontSize: 13.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: headerGap),
                    _groupedCard(
                      c,
                      <Widget>[
                        _menuRow(
                          key: const Key('profile-089-requests-row'),
                          c: c,
                          icon: Icons.description_outlined,
                          title: 'Taleplerim ve teklifler',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenRequests != null) {
                              onOpenRequests!();
                            } else {
                              router?.push('/requests');
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-089-jobs-row'),
                          c: c,
                          icon: Icons.build_outlined,
                          title: 'Aktif işlerim',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenJobs != null) {
                              onOpenJobs!();
                            } else {
                              router?.push('/jobs/preview/delivered');
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-089-saved-row'),
                          c: c,
                          icon: Icons.star_border_rounded,
                          title: 'Kaydettiklerim',
                          minHeight: rowMinH,
                          onTap: () =>
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Temsili önizleme: kaydedilenler yerel listede gösterilir.',
                              ),
                            ),
                          ),
                        ),
                        _menuRow(
                          key: const Key('profile-089-edit-row'),
                          c: c,
                          icon: Icons.edit_outlined,
                          title: 'Profili düzenle',
                          minHeight: rowMinH,
                          onTap: () {
                            if (router != null) {
                              router.push('/profile/edit');
                            } else {
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Temsili önizleme: profil düzenleme (095) sonraki gruptadır.',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-089-settings-row'),
                          c: c,
                          icon: Icons.settings_outlined,
                          title: 'Ayarlar',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenSettings != null) {
                              onOpenSettings!();
                            } else {
                              router?.push(kSettingsPreviewPath);
                            }
                          },
                        ),
                      ],
                      key: const Key('profile-089-card'),
                    ),
                  ],
                ),
              ),
              _bottomPrimaryCta(
                key: const Key('profile-089-become-pro-cta'),
                c: c,
                label: 'Usta ol',
                onPressed: () {
                  if (onBecomePro != null) {
                    onBecomePro!();
                  } else {
                    router?.push('/become-pro');
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 090: Emre Yılmaz (Usta profili) — ustanın kendi ekranında kazanç ve profil düzenleme yolları (`Ayarlar → 098`).
class ProProfilePreview090Screen extends ConsumerWidget {
  const ProProfilePreview090Screen({
    super.key,
    this.args,
    this.onOpenProPanel,
    this.onOpenPosts,
    this.onOpenSettings,
  });

  final ProfilePreviewArgs? args;
  final VoidCallback? onOpenProPanel;
  final VoidCallback? onOpenPosts;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    final GoRouter? router = GoRouter.maybeOf(context);
    final ProfilePreviewArgs? data = _resolveProfileArgs(ref, args);

    if (!canAccessPersonalProfile088(auth)) {
      return _guardScaffold(
        context,
        title: 'Usta profili',
        messageKey: const Key('profile-090-guest-guard'),
        emptyTitle: 'Usta ekranı için giriş gerekir.',
        emptyMessage:
            'Misafir keşfetmeye devam edebilir; usta paneli ve kazanç yolları için giriş yapın.',
        actionLabel: 'Giriş yap',
        onAction: () => router?.push('/login'),
      );
    }
    if (!canOpenProDashboard090(auth)) {
      return _guardScaffold(
        context,
        title: 'Usta profili',
        messageKey: const Key('profile-090-role-guard'),
        emptyTitle: 'Müşteri ve usta hesapları ayrıdır.',
        emptyMessage:
            'Usta paneli, hizmet düzenleme ve ödeme bilgileri yalnız usta hesabında görünür.',
      );
    }
    if (data == null) {
      return _guardScaffold(
        context,
        title: 'Usta profili',
        messageKey: const Key('profile-090-empty-data'),
        emptyTitle: 'Önizleme verisi bulunamadı.',
        emptyMessage:
            'Yerel örnek modu kapalıyken demo usta profili gösterilmez.',
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: Text(
          data.proHandle,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('profile-090-settings-icon'),
            tooltip: 'Ayarlar',
            icon: Icon(Icons.settings_outlined, color: c.textPrimary),
            onPressed: () {
              if (onOpenSettings != null) {
                onOpenSettings!();
              } else {
                router?.push(kSettingsPreviewPath);
              }
            },
          ),
        ],
      ),
      bottomNavigationBar: _profileNavBar(context),
      body: Builder(
        builder: (BuildContext bodyCtx) {
          final double vh = MediaQuery.sizeOf(bodyCtx).height;
          final bool tall = vh >= 720;
          final double topPad = tall ? 18.0 : 6.0;
          final double avatarSize = tall ? 86.0 : 62.0;
          final double headerGap = tall ? 28.0 : 12.0;
          final double rowMinH = tall ? 90.0 : 54.0;
          return Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, topPad, 16, 12),
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 4),
                      child: Row(
                        children: <Widget>[
                          ClipOval(
                            child: Image.asset(
                              _kHeroMarangozAsset,
                              width: avatarSize,
                              height: avatarSize,
                              fit: BoxFit.cover,
                              alignment: const Alignment(-0.2, -0.35),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        data.proName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    _verifiedBlueBadge(),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  data.proSubtitle,
                                  style: TextStyle(
                                      color: c.textMuted, fontSize: 13.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: headerGap),
                    _groupedCard(
                      c,
                      <Widget>[
                        _menuRow(
                          key: const Key('profile-090-panel-row'),
                          c: c,
                          icon: Icons.build_outlined,
                          title: 'Usta panelim',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenProPanel != null) {
                              onOpenProPanel!();
                            } else {
                              router?.push('/requests?tab=pro');
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-090-posts-row'),
                          c: c,
                          icon: Icons.featured_video_outlined,
                          title: 'Gönderilerim',
                          minHeight: rowMinH,
                          onTap: () {
                            if (onOpenPosts != null) {
                              onOpenPosts!();
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      MyPostsPreview091Screen(args: data),
                                ),
                              );
                            }
                          },
                        ),
                        _menuRow(
                          key: const Key('profile-090-verification-row'),
                          c: c,
                          icon: Icons.check_circle,
                          iconColor: const Color(0xFF1C7C45),
                          title: 'Doğrulama durumu',
                          minHeight: rowMinH,
                          onTap: () =>
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Doğrulama durumu (094) bir sonraki gruptadır.',
                              ),
                            ),
                          ),
                        ),
                        _menuRow(
                          key: const Key('profile-090-services-row'),
                          c: c,
                          icon: Icons.edit_outlined,
                          title: 'Hizmetleri düzenle',
                          minHeight: rowMinH,
                          onTap: () =>
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Hizmetleri düzenle (096) bir sonraki gruptadır.',
                              ),
                            ),
                          ),
                        ),
                        _menuRow(
                          key: const Key('profile-090-payout-row'),
                          c: c,
                          icon: Icons.credit_card_outlined,
                          title: 'Ödeme bilgileri',
                          minHeight: rowMinH,
                          onTap: () =>
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Ödeme bilgileri (131) sonraki gruplardadır; gerçek banka çağrısı yapılmaz.',
                              ),
                            ),
                          ),
                        ),
                      ],
                      key: const Key('profile-090-card'),
                    ),
                  ],
                ),
              ),
              _bottomPrimaryCta(
                key: const Key('profile-090-settings-cta'),
                c: c,
                label: 'Ayarlar',
                onPressed: () {
                  if (onOpenSettings != null) {
                    onOpenSettings!();
                  } else {
                    router?.push(kSettingsPreviewPath);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 091: Gönderilerim — ızgarada içerik seçilir, yayınlanmamış taslaklar yalnız sahibine ayrı gösterilir (`Yeni paylaşım → 008`).
class MyPostsPreview091Screen extends ConsumerStatefulWidget {
  const MyPostsPreview091Screen({
    super.key,
    this.args,
    this.onNewPost,
  });

  final ProfilePreviewArgs? args;
  final VoidCallback? onNewPost;

  @override
  ConsumerState<MyPostsPreview091Screen> createState() =>
      _MyPostsPreview091ScreenState();
}

String _authSessionKey091(AuthState auth) =>
    '${auth.step.name}|${auth.isLoggedIn}|${auth.isSuspended}|${auth.phone ?? ''}|${auth.user?.id ?? -1}|${auth.user?.role ?? ''}|${auth.user?.handle ?? ''}|${auth.user?.isPro ?? false}';

class _MyPostsPreview091ScreenState
    extends ConsumerState<MyPostsPreview091Screen> {
  ProfilePreviewArgs? _localArgs;
  final ValueNotifier<int> _sessionEpoch = ValueNotifier<int>(0);
  String? _lastSessionKey;
  int? _pendingActionEpoch;
  String? _pendingPostId;

  @override
  void dispose() {
    _sessionEpoch.dispose();
    super.dispose();
  }

  ProfilePreviewArgs? _activeArgs(ProfilePreviewArgs? resolved) {
    if (_localArgs != null) return _localArgs;
    if (resolved != null) {
      _localArgs = resolved;
    }
    return _localArgs;
  }

  Future<void> _openPostActions(
    BuildContext context,
    ProfilePreviewArgs current,
    SyntheticProfilePost post,
  ) async {
    final AuthState initialAuth = ref.read(authControllerProvider);
    final int capturedEpoch = _sessionEpoch.value;
    final String capturedSessionKey = _authSessionKey091(initialAuth);
    _pendingActionEpoch = capturedEpoch;
    _pendingPostId = post.id;
    await showPostActions092Sheet(
      context,
      auth: initialAuth,
      post: post,
      sessionEpoch: _sessionEpoch,
      expectedEpoch: capturedEpoch,
      onDeleteConfirmed: () {
        if (!mounted) return;
        if (_sessionEpoch.value != capturedEpoch ||
            _pendingActionEpoch != capturedEpoch ||
            _pendingPostId != post.id) {
          return;
        }
        final AuthState liveAuth = ref.read(authControllerProvider);
        if (_authSessionKey091(liveAuth) != capturedSessionKey) return;
        final ProfilePreviewArgs? updated = removePostLocally093(
          auth: liveAuth,
          current: _localArgs ?? current,
          postId: post.id,
        );
        _pendingActionEpoch = null;
        _pendingPostId = null;
        if (updated == null) return;
        setState(() {
          _localArgs = updated;
        });
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            key: const Key('posts-091-job-preserved-notice'),
            content: Text(
              'Paylaşım önizlemeden kaldırıldı. İş kaydı (${post.linkedJobCode}) korunur.',
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final AuthState auth = ref.watch(authControllerProvider);
    _lastSessionKey ??= _authSessionKey091(auth);
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      final String prevKey =
          prev == null ? (_lastSessionKey ?? '') : _authSessionKey091(prev);
      final String nextKey = _authSessionKey091(next);
      if (prevKey != nextKey) {
        _lastSessionKey = nextKey;
        _sessionEpoch.value = _sessionEpoch.value + 1;
        _pendingActionEpoch = null;
        _pendingPostId = null;
      }
    });
    final GoRouter? router = GoRouter.maybeOf(context);
    final ProfilePreviewArgs? resolved = _resolveProfileArgs(ref, widget.args);
    final ProfilePreviewArgs? data = _activeArgs(resolved);

    if (!canAccessPersonalProfile088(auth)) {
      return _guardScaffold(
        context,
        title: 'Gönderilerim',
        messageKey: const Key('posts-091-guest-guard'),
        emptyTitle: 'Gönderiler için giriş gerekir.',
        emptyMessage:
            'Misafir keşfetmeye devam edebilir; taslaklar ve yönetim menüsü kapalıdır.',
        actionLabel: 'Giriş yap',
        onAction: () => router?.push('/login'),
      );
    }

    if (data == null) {
      return _guardScaffold(
        context,
        title: 'Gönderilerim',
        messageKey: const Key('posts-091-empty-data'),
        emptyTitle: 'Önizleme verisi bulunamadı.',
        emptyMessage:
            'Yerel örnek modu kapalıyken demo gönderi ızgarası gösterilmez.',
      );
    }

    final bool ownerCanSeeDrafts =
        canViewDrafts091(auth: auth, ownerUserId: data.proUserId);
    final bool ownerCanManage = data.posts.isNotEmpty &&
        canManagePost092(auth: auth, post: data.posts.first);

    if (!ownerCanSeeDrafts) {
      return _guardScaffold(
        context,
        title: 'Gönderilerim',
        messageKey: const Key('posts-091-owner-guard'),
        emptyTitle: 'Yalnız gönderi sahibi erişebilir.',
        emptyMessage:
            'Taslaklar ve gönderi silme/düzenleme işlemleri gizli tutulur.',
      );
    }

    final SyntheticProfilePost? primaryPost =
        data.posts.isNotEmpty ? data.posts.first : null;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('profile-088-back-btn'),
          tooltip: 'Geri',
          icon: Icon(Icons.arrow_back, color: c.textPrimary),
          onPressed: () {
            final NavigatorState nav = Navigator.of(context);
            if (nav.canPop()) {
              nav.pop();
            } else {
              router?.go('/feed');
            }
          },
        ),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Gönderilerim',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('posts-091-more-btn'),
            tooltip: 'Gönderi işlemleri',
            icon: Icon(Icons.more_horiz_rounded, color: c.textPrimary),
            onPressed: primaryPost == null || !ownerCanManage
                ? null
                : () => _openPostActions(context, data, primaryPost),
          ),
        ],
      ),
      bottomNavigationBar: _profileNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              children: <Widget>[
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: data.posts.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.06,
                  ),
                  itemBuilder: (_, int i) {
                    final SyntheticProfilePost post = data.posts[i];
                    return InkWell(
                      key: Key('posts-091-tile-${post.id}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _openPostActions(context, data, post),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            Image.asset(
                              post.assetPath,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -0.35),
                              errorBuilder: (_, __, ___) => Container(
                                color: c.bgElevated,
                                child: Icon(Icons.play_arrow_rounded,
                                    color: c.amberText),
                              ),
                            ),
                            Positioned(
                              left: 6,
                              bottom: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const Icon(
                                      Icons.play_arrow_outlined,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      '${post.viewsCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  ownerCanSeeDrafts
                      ? '${data.totalPostsCount} paylaşım · ${data.draftsCount} taslak'
                      : '${data.totalPostsCount} paylaşım',
                  key: const Key('posts-091-summary'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (data.lastRemovedJobCode != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    'İş kaydı (${data.lastRemovedJobCode}) korundu.',
                    key: const Key('posts-091-job-preserved-label'),
                    style: TextStyle(
                      color: c.amberText,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _groupedCard(c, <Widget>[
                  _menuRow(
                    key: const Key('posts-091-actions-row'),
                    c: c,
                    icon: Icons.featured_video_outlined,
                    title: 'Gönderi işlemleri',
                    onTap: primaryPost == null || !ownerCanManage
                        ? null
                        : () => _openPostActions(context, data, primaryPost),
                  ),
                  _menuRow(
                    key: const Key('posts-091-highlights-row'),
                    c: c,
                    icon: Icons.star_border_rounded,
                    title: 'Öne çıkanlar',
                    onTap: () =>
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Öne çıkanlar (121) sonraki gruplardadır.',
                        ),
                      ),
                    ),
                  ),
                  if (ownerCanSeeDrafts)
                    _menuRow(
                      key: const Key('posts-091-drafts-row'),
                      c: c,
                      icon: Icons.description_outlined,
                      title: 'Taslaklar',
                      onTap: () =>
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Taslak gizliliği: ${data.draftsCount} taslak yalnızca hesap sahibine görünür.',
                          ),
                        ),
                      ),
                    ),
                ]),
              ],
            ),
          ),
          _bottomPrimaryCta(
            key: const Key('posts-091-new-post-cta'),
            c: c,
            label: 'Yeni paylaşım',
            onPressed: () {
              if (widget.onNewPost != null) {
                widget.onNewPost!();
              } else {
                router?.push('/upload');
              }
            },
          ),
        ],
      ),
    );
  }
}

/// 092: Gönderi işlemleri — yalnız gönderi sahibi paylaşımını yönetir (`Kapat → 091`, `Gönderiyi sil → 093`).
Future<void> showPostActions092Sheet(
  BuildContext context, {
  required AuthState auth,
  required SyntheticProfilePost post,
  ValueListenable<int>? sessionEpoch,
  int? expectedEpoch,
  VoidCallback? onDeleteConfirmed,
}) async {
  final int targetEpoch = expectedEpoch ?? sessionEpoch?.value ?? 0;
  if (sessionEpoch != null && sessionEpoch.value != targetEpoch) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext _) => _PostActions092SheetBody(
      hostContext: context,
      initialAuth: auth,
      post: post,
      sessionEpoch: sessionEpoch,
      expectedEpoch: targetEpoch,
      onDeleteConfirmed: onDeleteConfirmed,
    ),
  );
}

class _PostActions092SheetBody extends ConsumerStatefulWidget {
  const _PostActions092SheetBody({
    required this.hostContext,
    required this.initialAuth,
    required this.post,
    required this.expectedEpoch,
    this.sessionEpoch,
    this.onDeleteConfirmed,
  });

  final BuildContext hostContext;
  final AuthState initialAuth;
  final SyntheticProfilePost post;
  final ValueListenable<int>? sessionEpoch;
  final int expectedEpoch;
  final VoidCallback? onDeleteConfirmed;

  @override
  ConsumerState<_PostActions092SheetBody> createState() =>
      _PostActions092SheetBodyState();
}

class _PostActions092SheetBodyState
    extends ConsumerState<_PostActions092SheetBody> {
  late final String _initialSessionKey;
  ModalRoute<dynamic>? _route;
  bool _invalidated = false;

  @override
  void initState() {
    super.initState();
    _initialSessionKey = _authSessionKey091(widget.initialAuth);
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
    if (_invalidated) {
      _dismissRoute();
    }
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
    if (!_invalidated) {
      _invalidated = true;
    }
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
        nav.pop();
      } else {
        nav.removeRoute(route);
      }
    });
  }

  bool _isStale(AuthState liveAuth) =>
      _invalidated ||
      (widget.sessionEpoch != null &&
          widget.sessionEpoch!.value != widget.expectedEpoch) ||
      _authSessionKey091(liveAuth) != _initialSessionKey;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (_authSessionKey091(next) != _initialSessionKey ||
          (prev != null &&
              _authSessionKey091(prev) != _authSessionKey091(next))) {
        _invalidateAndClose();
      }
    });
    final AuthState liveAuth = ref.watch(authControllerProvider);
    final bool canManage = !_isStale(liveAuth) &&
        canManagePost092(auth: liveAuth, post: widget.post);
    final double vh = MediaQuery.sizeOf(context).height;
    final double minSheetH = (vh * 0.54).clamp(0.0, vh * 0.78);
    final double rowPad = vh >= 720 ? 8.0 : 4.0;
    final double headerGap = vh >= 720 ? 22.0 : 12.0;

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
            key: const Key('post-092-sheet-surface'),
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
                        'Gönderi işlemleri',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${widget.post.captionSummary} · ${widget.post.likesCount} beğeni',
                        style: TextStyle(color: c.textMuted, fontSize: 13.5),
                      ),
                      SizedBox(height: headerGap),
                      if (!canManage)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Bu gönderi yalnızca sahibi tarafından yönetilebilir.',
                            key: const Key('post-092-owner-guard'),
                            style: TextStyle(
                              color: c.accentCoral,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else ...<Widget>[
                        ListTile(
                          key: const Key('post-092-edit-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading:
                              Icon(Icons.edit_outlined, color: c.amberText),
                          title: const Text('Açıklamayı düzenle',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            final AuthState curAuth =
                                ref.read(authControllerProvider);
                            if (_isStale(curAuth)) {
                              _invalidateAndClose();
                              return;
                            }
                            Navigator.of(context).pop();
                            ScaffoldMessenger.maybeOf(widget.hostContext)
                                ?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Temsili önizleme: "${widget.post.title}" düzenlemesi sunucuya gitmez.',
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('post-092-share-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading:
                              Icon(Icons.ios_share_rounded, color: c.amberText),
                          title: const Text('Paylaş',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () {
                            final AuthState curAuth =
                                ref.read(authControllerProvider);
                            if (_isStale(curAuth)) {
                              _invalidateAndClose();
                              return;
                            }
                            Navigator.of(context).pop();
                            ScaffoldMessenger.maybeOf(widget.hostContext)
                                ?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Temsili önizleme: "${widget.post.title}" paylaşımı dışarı gönderilmez.',
                                ),
                              ),
                            );
                          },
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        ListTile(
                          key: const Key('post-092-delete-row'),
                          contentPadding:
                              EdgeInsets.symmetric(vertical: rowPad),
                          leading: Icon(Icons.delete_outline_rounded,
                              color: c.accentCoral),
                          title: Text('Gönderiyi sil',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: c.accentCoral)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () async {
                            final AuthState curAuth =
                                ref.read(authControllerProvider);
                            if (_isStale(curAuth)) {
                              _invalidateAndClose();
                              return;
                            }
                            Navigator.of(context).pop();
                            final bool confirmed =
                                await showDeletePost093Dialog(
                              widget.hostContext,
                              auth: curAuth,
                              post: widget.post,
                              sessionEpoch: widget.sessionEpoch,
                              expectedEpoch: widget.expectedEpoch,
                            );
                            if (confirmed &&
                                (widget.sessionEpoch == null ||
                                    widget.sessionEpoch!.value ==
                                        widget.expectedEpoch)) {
                              widget.onDeleteConfirmed?.call();
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('post-092-close-cta'),
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Kapat'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 093: Gönderiyi sil? — iş kaydını koruyarak açık paylaşımı kaldırma onayı (`Gönderiyi sil → 091`, `Vazgeç` destekli).
Future<bool> showDeletePost093Dialog(
  BuildContext context, {
  required AuthState auth,
  required SyntheticProfilePost post,
  ValueListenable<int>? sessionEpoch,
  int? expectedEpoch,
}) async {
  final int targetEpoch = expectedEpoch ?? sessionEpoch?.value ?? 0;
  if (sessionEpoch != null && sessionEpoch.value != targetEpoch) return false;
  if (!canManagePost092(auth: auth, post: post)) return false;
  final bool? res = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext _) => _DeletePost093DialogBody(
      initialAuth: auth,
      post: post,
      sessionEpoch: sessionEpoch,
      expectedEpoch: targetEpoch,
    ),
  );
  if (sessionEpoch != null && sessionEpoch.value != targetEpoch) return false;
  return res ?? false;
}

class _DeletePost093DialogBody extends ConsumerStatefulWidget {
  const _DeletePost093DialogBody({
    required this.initialAuth,
    required this.post,
    required this.expectedEpoch,
    this.sessionEpoch,
  });

  final AuthState initialAuth;
  final SyntheticProfilePost post;
  final ValueListenable<int>? sessionEpoch;
  final int expectedEpoch;

  @override
  ConsumerState<_DeletePost093DialogBody> createState() =>
      _DeletePost093DialogBodyState();
}

class _DeletePost093DialogBodyState
    extends ConsumerState<_DeletePost093DialogBody> {
  late final String _initialSessionKey;
  ModalRoute<dynamic>? _route;
  bool _invalidated = false;

  @override
  void initState() {
    super.initState();
    _initialSessionKey = _authSessionKey091(widget.initialAuth);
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
    if (_invalidated) {
      _dismissRoute();
    }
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
    if (!_invalidated) {
      _invalidated = true;
    }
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
        nav.pop(false);
      } else {
        nav.removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (_authSessionKey091(next) != _initialSessionKey ||
          (prev != null &&
              _authSessionKey091(prev) != _authSessionKey091(next))) {
        _invalidateAndClose();
      }
    });
    final AuthState curAuth = ref.watch(authControllerProvider);
    if (_authSessionKey091(curAuth) != _initialSessionKey ||
        (widget.sessionEpoch != null &&
            widget.sessionEpoch!.value != widget.expectedEpoch)) {
      _invalidateAndClose();
    }

    return Dialog(
      backgroundColor: c.bgPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: c.accentCoral.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.info_outline_rounded,
                    color: c.accentCoral, size: 26),
              ),
            ),
            const SizedBox(height: 14),
            Semantics(
              header: true,
              container: true,
              child: const Text(
                'Gönderiyi sil?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              container: true,
              child: Text(
                'Bu gönderi profilinden ve keşif akışından kaldırılacak.',
                key: const Key('post-093-scope-note'),
                style: TextStyle(color: c.textMuted, fontSize: 13.5),
              ),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  widget.post.assetPath,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 44,
                    height: 44,
                    color: c.bgElevated,
                    child: Icon(Icons.handyman_outlined, color: c.amberText),
                  ),
                ),
              ),
              title: Text(
                widget.post.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Semantics(
                container: true,
                child: Text(
                  'İş kaydı korunur',
                  key: const Key('post-093-job-preserved-note'),
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
              ),
            ),
            Divider(height: 1, color: c.borderSubtle),
            ListTile(
              key: const Key('post-093-cancel-row'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.arrow_back_rounded, color: c.textMuted),
              title: const Text('Vazgeç',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              trailing: Icon(Icons.chevron_right_rounded, color: c.textMuted),
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('post-093-confirm-cta'),
              onPressed: () {
                final AuthState liveAuth = ref.read(authControllerProvider);
                final bool epochMismatch = widget.sessionEpoch != null &&
                    widget.sessionEpoch!.value != widget.expectedEpoch;
                if (_invalidated ||
                    epochMismatch ||
                    _authSessionKey091(liveAuth) != _initialSessionKey ||
                    !canManagePost092(auth: liveAuth, post: widget.post)) {
                  Navigator.of(context).pop(false);
                  return;
                }
                Navigator.of(context).pop(true);
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: c.accentCoral,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15.5),
              ),
              child: const Text('Gönderiyi sil'),
            ),
          ],
        ),
      ),
    );
  }
}
