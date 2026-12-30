import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import 'profile_preview_screens.dart'
    show
        canAccessPersonalProfile088,
        kProfilePreviewCustomerPath,
        kProfilePreviewGuestPath,
        kProfilePreviewProPath;

const String kSettingsPreviewPath = '/settings/preview';
const String kSettingsPreviewNotificationsPath =
    '/settings/preview/notifications';
const String kSettingsPreviewBlockedPath = '/settings/preview/blocked';
const String kSettingsPreviewAccountSwitchPath =
    '/settings/preview/account-switch';
const String kSettingsPreviewAddAccountPath = '/settings/preview/add-account';
const String kSettingsPreviewLogoutPath = '/settings/preview/logout';
const String kSettingsPreviewDeletePath = '/settings/preview/delete';
const String kSettingsPreviewDeleteReceivedPath =
    '/settings/preview/delete-received';

const String _kElifPhotoAsset = 'assets/brand/ustanomi_sample_elif.png';
const String _kEmreAvatarAsset = 'assets/brand/ustanomi_hero_marangoz.png';
const String _kDolapPhotoAsset = 'assets/brand/ustanomi_sample_dolap.png';
const String _kAysePhotoAsset = 'assets/brand/ustanomi_sample_ayse.png';

String _authSessionKey098(AuthState auth) =>
    '${auth.step.name}|${auth.isLoggedIn}|${auth.isSuspended}|${auth.phone ?? ''}|${auth.user?.id ?? -1}|${auth.user?.role ?? ''}|${auth.user?.handle ?? ''}|${auth.user?.isPro ?? false}';

/// Ends the active session on 103 logout / 105 verified post-delete return.
/// Keeps sample-media previews isolated from live `api/me.php` calls, while
/// clearing local `AuthController` + `SessionStore` + `ApiClient` state so
/// route guards immediately treat the visitor as signed out.
Future<void> _endPreviewSessionSafely(WidgetRef ref) async {
  final AuthController authCtrl = ref.read(authControllerProvider.notifier);
  if (ref.read(apiClientProvider).isConfigured &&
      ref.read(localSampleMediaProvider)) {
    await authCtrl.handleSessionExpired(
      ApiException('Önizleme oturumu kapatıldı.'),
    );
    authCtrl.acknowledgeSessionExpired();
    ref.read(apiClientProvider).resetSession();
  } else {
    await authCtrl.logout();
  }
}

/// Auth guard for `098–104`: requires an active, non-suspended session.
bool canAccessSettings098(AuthState auth) => canAccessPersonalProfile088(auth);

/// Marketing/follow toggles stay strictly separated from transactional job/payment alerts (`099`).
bool hasSeparateMarketingConsent099(NotificationPrefs099Data prefs) =>
    prefs.transactionalMap.isNotEmpty && prefs.marketingMap.isNotEmpty;

/// Unblocking (`100`) requires an explicit user confirmation and only removes the matching user.
BlockedUsers100Data? unblockUserExplicitly100({
  required AuthState auth,
  required BlockedUsers100Data current,
  required int userId,
  required bool userConfirmed,
}) {
  if (!canAccessSettings098(auth) || !userConfirmed) return null;
  final bool exists =
      current.users.any((BlockedUserPreview100 u) => u.userId == userId);
  if (!exists) return null;
  return current.copyWith(
    users: current.users
        .where((BlockedUserPreview100 u) => u.userId != userId)
        .toList(),
  );
}

/// Account switch (`101`) resets previous account's private draft state.
AccountSwitch101Result? switchAccountLocally101({
  required AuthState auth,
  required List<DeviceAccount101> accounts,
  required int targetUserId,
}) {
  if (!canAccessSettings098(auth)) return null;
  final DeviceAccount101? target = accounts
      .cast<DeviceAccount101?>()
      .firstWhere((DeviceAccount101? a) => a?.userId == targetUserId,
          orElse: () => null);
  if (target == null) return null;
  return AccountSwitch101Result(
    selectedAccount: target,
    accounts: accounts
        .map((DeviceAccount101 a) =>
            a.copyWith(isActive: a.userId == targetUserId))
        .toList(),
    clearedPreviousPrivateData: true,
  );
}

/// Verified account deletion receipt (`104 → 105`): never fabricate a ticket
/// code without an explicit confirmed response.
class DeleteRequestReceipt105 {
  const DeleteRequestReceipt105({
    required this.serverConfirmed,
    this.requestCode,
    this.serverMessage,
  });

  final bool serverConfirmed;
  final String? requestCode;
  final String? serverMessage;
}

/// Strictly parses a backend response into [DeleteRequestReceipt105].
/// Only confirms when the HTTP payload is a Map with `status == 'ok'` (or
/// `confirmed == true`) and a non-empty `requestCode`/`ticketCode`.
DeleteRequestReceipt105 parseDeleteRequestReceipt105(Object? payload) {
  if (payload is! Map) {
    return const DeleteRequestReceipt105(
      serverConfirmed: false,
      serverMessage:
          'Sunucudan doğrulanmış bir silme talebi yanıtı alınamadı.',
    );
  }
  final String status = '${payload['status'] ?? ''}'.trim().toLowerCase();
  final bool explicitOk = status == 'ok' || payload['confirmed'] == true;
  final String? message = payload['message'] is String &&
          (payload['message'] as String).trim().isNotEmpty
      ? (payload['message'] as String).trim()
      : null;
  final Object? rawCode = payload['requestCode'] ?? payload['ticketCode'];
  final String code = rawCode is String ? rawCode.trim() : '';
  if (!explicitOk || code.isEmpty) {
    return DeleteRequestReceipt105(
      serverConfirmed: false,
      serverMessage: message ??
          'Sunucudan doğrulanmış bir silme talebi numarası alınmadı.',
    );
  }
  return DeleteRequestReceipt105(
    serverConfirmed: true,
    requestCode: code,
    serverMessage: message,
  );
}

/// Returns true only when an explicit server response confirmed the request
/// and supplied a non-empty ticket code.
bool hasServerConfirmedDeleteTicket105(DeleteRequestReceipt105? receipt) {
  if (receipt == null || !receipt.serverConfirmed) return false;
  final String code = receipt.requestCode?.trim() ?? '';
  return code.isNotEmpty;
}

Widget _settingsBackLeading(
  BuildContext context, {
  Key? buttonKey,
  VoidCallback? onFallback,
}) {
  return IconButton(
    key: buttonKey,
    tooltip: 'Geri',
    icon: Icon(Icons.arrow_back, color: context.colors.textPrimary),
    onPressed: () {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else if (onFallback != null) {
        onFallback();
      } else {
        GoRouter.maybeOf(context)?.go(kSettingsPreviewPath);
      }
    },
  );
}

/// Notification preferences model (`099`).
class NotificationPrefs099Data {
  const NotificationPrefs099Data({
    this.newOffers = true,
    this.messages = true,
    this.appointmentReminders = true,
    this.paymentAndDisputeResults = true,
    this.followedPros = false,
    this.campaignsAndPromos = false,
  });

  final bool newOffers;
  final bool messages;
  final bool appointmentReminders;
  final bool paymentAndDisputeResults;
  final bool followedPros;
  final bool campaignsAndPromos;

  Map<String, bool> get transactionalMap => <String, bool>{
        'newOffers': newOffers,
        'messages': messages,
        'appointmentReminders': appointmentReminders,
        'paymentAndDisputeResults': paymentAndDisputeResults,
      };

  Map<String, bool> get marketingMap => <String, bool>{
        'followedPros': followedPros,
        'campaignsAndPromos': campaignsAndPromos,
      };

  NotificationPrefs099Data copyWith({
    bool? newOffers,
    bool? messages,
    bool? appointmentReminders,
    bool? paymentAndDisputeResults,
    bool? followedPros,
    bool? campaignsAndPromos,
  }) =>
      NotificationPrefs099Data(
        newOffers: newOffers ?? this.newOffers,
        messages: messages ?? this.messages,
        appointmentReminders: appointmentReminders ?? this.appointmentReminders,
        paymentAndDisputeResults:
            paymentAndDisputeResults ?? this.paymentAndDisputeResults,
        followedPros: followedPros ?? this.followedPros,
        campaignsAndPromos: campaignsAndPromos ?? this.campaignsAndPromos,
      );

  @override
  bool operator ==(Object other) =>
      other is NotificationPrefs099Data &&
      other.newOffers == newOffers &&
      other.messages == messages &&
      other.appointmentReminders == appointmentReminders &&
      other.paymentAndDisputeResults == paymentAndDisputeResults &&
      other.followedPros == followedPros &&
      other.campaignsAndPromos == campaignsAndPromos;

  @override
  int get hashCode => Object.hash(
        newOffers,
        messages,
        appointmentReminders,
        paymentAndDisputeResults,
        followedPros,
        campaignsAndPromos,
      );
}

class BlockedUserPreview100 {
  const BlockedUserPreview100({
    required this.userId,
    required this.displayName,
    this.avatarAsset,
  });

  final int userId;
  final String displayName;
  final String? avatarAsset;
}

class BlockedUsers100Data {
  const BlockedUsers100Data({
    required this.users,
    this.hasOngoingJobSupport = true,
  });

  final List<BlockedUserPreview100> users;
  final bool hasOngoingJobSupport;

  factory BlockedUsers100Data.demo() => const BlockedUsers100Data(
        users: <BlockedUserPreview100>[
          BlockedUserPreview100(
            userId: 101,
            displayName: 'Emre Yılmaz',
            avatarAsset: _kEmreAvatarAsset,
          ),
        ],
        hasOngoingJobSupport: true,
      );

  BlockedUsers100Data copyWith({
    List<BlockedUserPreview100>? users,
    bool? hasOngoingJobSupport,
  }) =>
      BlockedUsers100Data(
        users: users ?? this.users,
        hasOngoingJobSupport: hasOngoingJobSupport ?? this.hasOngoingJobSupport,
      );
}

class DeviceAccount101 {
  const DeviceAccount101({
    required this.userId,
    required this.displayName,
    required this.roleLabel,
    required this.isActive,
    this.avatarAsset,
  });

  final int userId;
  final String displayName;
  final String roleLabel;
  final bool isActive;
  final String? avatarAsset;

  DeviceAccount101 copyWith({bool? isActive}) => DeviceAccount101(
        userId: userId,
        displayName: displayName,
        roleLabel: roleLabel,
        isActive: isActive ?? this.isActive,
        avatarAsset: avatarAsset,
      );

  static List<DeviceAccount101> demoList() => const <DeviceAccount101>[
        DeviceAccount101(
          userId: 201,
          displayName: 'Elif Kaya',
          roleLabel: 'Müşteri',
          isActive: true,
          avatarAsset: _kElifPhotoAsset,
        ),
        DeviceAccount101(
          userId: 101,
          displayName: 'Emre Yılmaz',
          roleLabel: 'Usta',
          isActive: false,
          avatarAsset: _kEmreAvatarAsset,
        ),
      ];
}

class AccountSwitch101Result {
  const AccountSwitch101Result({
    required this.selectedAccount,
    required this.accounts,
    required this.clearedPreviousPrivateData,
  });

  final DeviceAccount101 selectedAccount;
  final List<DeviceAccount101> accounts;
  final bool clearedPreviousPrivateData;
}

/// Strictly synthetic-only state for `098–105`: never touches real APIs,
/// databases, or destructive live endpoints.
class SyntheticSettingsPreviewState {
  const SyntheticSettingsPreviewState({
    this.isSyntheticPreview = true,
    this.prefs = const NotificationPrefs099Data(),
    this.prefsLoading = false,
    this.prefsSaving = false,
    this.prefsError,
    this.blockedData,
    this.blockedLoading = false,
    this.blockedError,
    this.accounts,
    this.switchError,
    this.clearedPrivateStateCount = 0,
    this.deleteBlockedByEscrow = false,
    this.lastDeleteTicketCode,
    this.sessionKey,
  });

  final bool isSyntheticPreview;
  final NotificationPrefs099Data prefs;
  final bool prefsLoading;
  final bool prefsSaving;
  final String? prefsError;
  final BlockedUsers100Data? blockedData;
  final bool blockedLoading;
  final String? blockedError;
  final List<DeviceAccount101>? accounts;
  final String? switchError;
  final int clearedPrivateStateCount;
  final bool deleteBlockedByEscrow;
  final String? lastDeleteTicketCode;
  final String? sessionKey;

  SyntheticSettingsPreviewState copyWith({
    NotificationPrefs099Data? prefs,
    bool? prefsLoading,
    bool? prefsSaving,
    String? prefsError,
    bool clearPrefsError = false,
    BlockedUsers100Data? blockedData,
    bool? blockedLoading,
    String? blockedError,
    bool clearBlockedError = false,
    List<DeviceAccount101>? accounts,
    String? switchError,
    bool clearSwitchError = false,
    int? clearedPrivateStateCount,
    bool? deleteBlockedByEscrow,
    String? lastDeleteTicketCode,
    String? sessionKey,
  }) =>
      SyntheticSettingsPreviewState(
        isSyntheticPreview: isSyntheticPreview,
        prefs: prefs ?? this.prefs,
        prefsLoading: prefsLoading ?? this.prefsLoading,
        prefsSaving: prefsSaving ?? this.prefsSaving,
        prefsError: clearPrefsError ? null : (prefsError ?? this.prefsError),
        blockedData: blockedData ?? this.blockedData,
        blockedLoading: blockedLoading ?? this.blockedLoading,
        blockedError:
            clearBlockedError ? null : (blockedError ?? this.blockedError),
        accounts: accounts ?? this.accounts,
        switchError:
            clearSwitchError ? null : (switchError ?? this.switchError),
        clearedPrivateStateCount:
            clearedPrivateStateCount ?? this.clearedPrivateStateCount,
        deleteBlockedByEscrow:
            deleteBlockedByEscrow ?? this.deleteBlockedByEscrow,
        lastDeleteTicketCode: lastDeleteTicketCode ?? this.lastDeleteTicketCode,
        sessionKey: sessionKey ?? this.sessionKey,
      );
}

class SyntheticSettingsPreviewController
    extends Notifier<SyntheticSettingsPreviewState> {
  @override
  SyntheticSettingsPreviewState build() {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool allowDemo = ref.watch(localSampleMediaProvider);
    return SyntheticSettingsPreviewState(
      sessionKey: _authSessionKey098(auth),
      blockedData: allowDemo
          ? BlockedUsers100Data.demo()
          : const BlockedUsers100Data(users: <BlockedUserPreview100>[]),
      accounts: allowDemo
          ? DeviceAccount101.demoList()
          : (auth.user != null
              ? <DeviceAccount101>[
                  DeviceAccount101(
                    userId: auth.user!.id,
                    displayName: auth.user!.displayName.isNotEmpty
                        ? auth.user!.displayName
                        : '@${auth.user!.handle}',
                    roleLabel: auth.user!.isPro ? 'Usta' : 'Müşteri',
                    isActive: true,
                  ),
                ]
              : const <DeviceAccount101>[]),
    );
  }

  void setPrefs(NotificationPrefs099Data next) {
    state = state.copyWith(prefs: next, clearPrefsError: true);
  }

  void simulatePrefsState({bool? loading, bool? saving, String? error}) {
    state = state.copyWith(
      prefsLoading: loading ?? state.prefsLoading,
      prefsSaving: saving ?? state.prefsSaving,
      prefsError: error,
      clearPrefsError: error == null,
    );
  }

  void retryPrefsLoad() {
    state = state.copyWith(
      prefsLoading: false,
      prefsSaving: false,
      clearPrefsError: true,
    );
  }

  void setBlockedData(BlockedUsers100Data next) {
    state = state.copyWith(blockedData: next, clearBlockedError: true);
  }

  void simulateBlockedState({bool? loading, String? error}) {
    state = state.copyWith(
      blockedLoading: loading ?? state.blockedLoading,
      blockedError: error,
      clearBlockedError: error == null,
    );
  }

  void retryBlockedLoad() {
    state = state.copyWith(blockedLoading: false, clearBlockedError: true);
  }

  void applyAccountSwitch(AccountSwitch101Result result) {
    state = state.copyWith(
      accounts: result.accounts,
      clearedPrivateStateCount: state.clearedPrivateStateCount + 1,
      clearSwitchError: true,
    );
  }

  void simulateSwitchError(String? error) {
    state = state.copyWith(
      switchError: error,
      clearSwitchError: error == null,
    );
  }

  void simulateDeleteBlocked409(bool blocked) {
    state = state.copyWith(deleteBlockedByEscrow: blocked);
  }

  void recordConfirmedDeleteReceipt(DeleteRequestReceipt105 receipt) {
    if (!hasServerConfirmedDeleteTicket105(receipt)) return;
    state = state.copyWith(lastDeleteTicketCode: receipt.requestCode!.trim());
  }
}

final NotifierProvider<SyntheticSettingsPreviewController,
        SyntheticSettingsPreviewState> syntheticSettingsPreviewProvider =
    NotifierProvider<SyntheticSettingsPreviewController,
        SyntheticSettingsPreviewState>(
  SyntheticSettingsPreviewController.new,
);

Widget? _settingsNavBar(BuildContext context) {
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

Widget _guardSettingsScaffold(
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
    bottomNavigationBar: _settingsNavBar(context),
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

Widget _groupedSurfaceCard(
  BuildContext context, {
  required List<Widget> children,
}) {
  final UstanomiColors c = context.colors;
  return Container(
    decoration: BoxDecoration(
      color: c.bgSurface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: c.borderSubtle),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
}

Widget _syntheticErrorBanner(
  BuildContext context, {
  required Key bannerKey,
  required Key retryKey,
  required String message,
  required VoidCallback onRetry,
}) {
  final UstanomiColors c = context.colors;
  return Semantics(
    liveRegion: true,
    child: Container(
      key: bannerKey,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.accentCoral.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.accentCoral.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline_rounded, color: c.accentCoral, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ),
          TextButton(
            key: retryKey,
            onPressed: onRetry,
            child: const Text('Tekrar dene'),
          ),
        ],
      ),
    ),
  );
}

Widget _settingsNavRow(
  BuildContext context, {
  required Key rowKey,
  required IconData icon,
  required String title,
  String? subtitle,
  Color? tint,
  VoidCallback? onTap,
}) {
  final UstanomiColors c = context.colors;
  final Color fg = tint ?? c.textPrimary;
  final Color ic = tint ?? c.textMuted;
  return Semantics(
    button: true,
    label: subtitle != null ? '$title, $subtitle' : title,
    child: InkWell(
      key: rowKey,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: ic),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 13, color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textMuted),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _dialogNavRow(
  BuildContext context, {
  required Key rowKey,
  required IconData icon,
  required String title,
  bool autofocus = false,
  VoidCallback? onTap,
}) {
  final UstanomiColors c = context.colors;
  return Semantics(
    button: true,
    label: title,
    child: InkWell(
      key: rowKey,
      autofocus: autofocus,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: c.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textMuted, size: 20),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _primaryGoldCta(
  BuildContext context, {
  required Key buttonKey,
  required String label,
  required VoidCallback? onPressed,
}) {
  final UstanomiColors c = context.colors;
  return SizedBox(
    width: double.infinity,
    height: 52,
    child: FilledButton(
      key: buttonKey,
      style: FilledButton.styleFrom(
        backgroundColor: c.accentAmber,
        foregroundColor: c.onAccent,
        shape: const StadiumBorder(),
      ),
      onPressed: onPressed,
      child: Text(
        label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

Widget _destructiveCoralCta(
  BuildContext context, {
  required Key buttonKey,
  required String label,
  required VoidCallback? onPressed,
}) {
  final UstanomiColors c = context.colors;
  return SizedBox(
    width: double.infinity,
    height: 48,
    child: FilledButton(
      key: buttonKey,
      style: FilledButton.styleFrom(
        backgroundColor: c.accentCoral,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
      ),
      onPressed: onPressed,
      child: Text(
        label,
        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

void _showInfoNote(BuildContext context, String title, String message) {
  showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Tamam'),
        ),
      ],
    ),
  );
}

/// 098: Ayarlar — hesap yönetimi, bildirimler ve gizlilik aynı menüde toplanır.
class SettingsPreview098Screen extends ConsumerStatefulWidget {
  const SettingsPreview098Screen({
    super.key,
    this.onBackToProfile,
    this.onOpenAccountSwitch,
    this.onOpenNotifications,
    this.onOpenAppearance,
    this.onOpenBlocked,
    this.onOpenLegal,
    this.onRequestLogout,
    this.onRequestDeleteAccount,
  });

  final VoidCallback? onBackToProfile;
  final VoidCallback? onOpenAccountSwitch;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenBlocked;
  final VoidCallback? onOpenLegal;
  final VoidCallback? onRequestLogout;
  final VoidCallback? onRequestDeleteAccount;

  @override
  ConsumerState<SettingsPreview098Screen> createState() =>
      _SettingsPreview098ScreenState();
}

class _SettingsPreview098ScreenState
    extends ConsumerState<SettingsPreview098Screen> {
  final ValueNotifier<int> _sessionEpoch = ValueNotifier<int>(0);
  String? _lastSessionKey;

  @override
  void dispose() {
    _sessionEpoch.dispose();
    super.dispose();
  }

  void _openAccountSwitch() {
    if (widget.onOpenAccountSwitch != null) {
      widget.onOpenAccountSwitch!();
      return;
    }
    showAccountSwitch101Sheet(
      context,
      sessionEpoch: _sessionEpoch,
      onAddAccount: () {
        showAddAccount102Sheet(
          context,
          sessionEpoch: _sessionEpoch,
        );
      },
    );
  }

  void _openNotifications() {
    if (widget.onOpenNotifications != null) {
      widget.onOpenNotifications!();
      return;
    }
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(kSettingsPreviewNotificationsPath);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const NotificationPrefsPreview099Screen(),
        ),
      );
    }
  }

  void _openBlocked() {
    if (widget.onOpenBlocked != null) {
      widget.onOpenBlocked!();
      return;
    }
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(kSettingsPreviewBlockedPath);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const BlockedUsersPreview100Screen(),
        ),
      );
    }
  }

  void _openLogout() {
    if (widget.onRequestLogout != null) {
      widget.onRequestLogout!();
      return;
    }
    showLogoutConfirm103Dialog(
      context,
      sessionEpoch: _sessionEpoch,
      onConfirmed: () async {
        final GoRouter? router = GoRouter.maybeOf(context);
        await _endPreviewSessionSafely(ref);
        if (!mounted) return;
        router?.go(kProfilePreviewGuestPath);
      },
    );
  }

  void _openDeleteAccount() {
    if (widget.onRequestDeleteAccount != null) {
      widget.onRequestDeleteAccount!();
      return;
    }
    showDeleteAccount104Sheet(
      context,
      sessionEpoch: _sessionEpoch,
      onProceed: (DeleteRequestReceipt105 receipt) {
        if (!hasServerConfirmedDeleteTicket105(receipt)) return;
        ref
            .read(syntheticSettingsPreviewProvider.notifier)
            .recordConfirmedDeleteReceipt(receipt);
        final GoRouter? router = GoRouter.maybeOf(context);
        if (router != null) {
          router.push(kSettingsPreviewDeleteReceivedPath, extra: receipt);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DeleteRequestReceived105Screen(
                requestCode: receipt.requestCode,
                serverConfirmed: receipt.serverConfirmed,
                serverMessage: receipt.serverMessage,
              ),
            ),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final String sessionKey = _authSessionKey098(auth);
    if (_lastSessionKey != null && _lastSessionKey != sessionKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sessionEpoch.value++;
      });
    }
    _lastSessionKey = sessionKey;

    if (!canAccessSettings098(auth)) {
      return _guardSettingsScaffold(
        context,
        title: 'Ayarlar',
        messageKey: const Key('settings-098-auth-guard'),
        emptyTitle: 'Oturum gerekli',
        emptyMessage: 'Ayarlar ve gizlilik kontrolleri için giriş yapmalısın.',
      );
    }

    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: IconButton(
          key: const Key('settings-098-back-arrow'),
          tooltip: 'Geri',
          icon: Icon(Icons.arrow_back, color: c.textPrimary),
          onPressed: widget.onBackToProfile ??
              () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                } else {
                  final String dest = (auth.user?.isPro ?? false)
                      ? kProfilePreviewProPath
                      : kProfilePreviewCustomerPath;
                  GoRouter.maybeOf(context)?.go(dest);
                }
              },
        ),
        backgroundColor: c.bgPrimary,
        title: const Text('Ayarlar',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => _showInfoNote(
              context,
              'Ayarlar (Önizleme)',
              'Hesap yönetimi, bildirimler ve gizlilik aynı menüde toplanır. Bu önizlemede gerçek sunucu veya hesap değişikliği yapılmaz.',
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settingsNavBar(context),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text(
                        'Hesap ve gizlilik',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _groupedSurfaceCard(
                      context,
                      children: <Widget>[
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-account-switch'),
                          icon: Icons.person_outline_rounded,
                          title: 'Hesap değiştir',
                          onTap: _openAccountSwitch,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-notifications'),
                          icon: Icons.notifications_none_rounded,
                          title: 'Bildirimler',
                          onTap: _openNotifications,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-appearance'),
                          icon: Icons.wb_sunny_outlined,
                          title: 'Görünüm',
                          onTap: widget.onOpenAppearance ??
                              () => _showInfoNote(
                                    context,
                                    'Görünüm',
                                    'Tema tercihi hesabın görünüm ayarlarında saklanır.',
                                  ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-blocked'),
                          icon: Icons.close_rounded,
                          title: 'Engellenenler',
                          tint: c.accentCoral,
                          onTap: _openBlocked,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-legal'),
                          icon: Icons.description_outlined,
                          title: 'Koşullar ve gizlilik',
                          onTap: widget.onOpenLegal ??
                              () => GoRouter.maybeOf(context)
                                  ?.push('/legal/gizlilik'),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-logout'),
                          icon: Icons.arrow_back_rounded,
                          title: 'Çıkış yap',
                          onTap: _openLogout,
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _settingsNavRow(
                          context,
                          rowKey: const Key('settings-098-delete-account'),
                          icon: Icons.delete_outline_rounded,
                          title: 'Hesabı sil',
                          tint: c.accentCoral,
                          onTap: _openDeleteAccount,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _primaryGoldCta(
                  context,
                  buttonKey: const Key('settings-098-back-profile'),
                  label: 'Profile dön',
                  onPressed: widget.onBackToProfile ??
                      () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          final String dest = (auth.user?.isPro ?? false)
                              ? kProfilePreviewProPath
                              : kProfilePreviewCustomerPath;
                          GoRouter.maybeOf(context)?.go(dest);
                        }
                      },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 099: Bildirim tercihleri — pazarlama izni işlem bildirimlerinden ayrı yönetilir.
class NotificationPrefsPreview099Screen extends ConsumerStatefulWidget {
  const NotificationPrefsPreview099Screen({
    super.key,
    this.initialPrefs,
    this.onSaved,
  });

  final NotificationPrefs099Data? initialPrefs;
  final ValueChanged<NotificationPrefs099Data>? onSaved;

  @override
  ConsumerState<NotificationPrefsPreview099Screen> createState() =>
      _NotificationPrefsPreview099ScreenState();
}

class _NotificationPrefsPreview099ScreenState
    extends ConsumerState<NotificationPrefsPreview099Screen> {
  late NotificationPrefs099Data _draft;
  String? _lastSessionKey;
  bool _initialized = false;

  Widget _switchRow(
    BuildContext context, {
    required Key rowKey,
    required String label,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final UstanomiColors c = context.colors;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Switch(
                key: rowKey,
                value: value,
                thumbColor: const WidgetStatePropertyAll<Color>(Colors.white),
                trackOutlineColor:
                    const WidgetStatePropertyAll<Color>(Colors.transparent),
                activeTrackColor: c.accentSecondary,
                inactiveTrackColor: c.borderSubtle,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final SyntheticSettingsPreviewState preview =
        ref.watch(syntheticSettingsPreviewProvider);
    final String sessionKey = _authSessionKey098(auth);
    if (!_initialized ||
        (_lastSessionKey != null && _lastSessionKey != sessionKey)) {
      _draft = widget.initialPrefs ?? preview.prefs;
      _initialized = true;
    }
    _lastSessionKey = sessionKey;

    if (!canAccessSettings098(auth)) {
      return _guardSettingsScaffold(
        context,
        title: 'Bildirim tercihleri',
        messageKey: const Key('notif-099-auth-guard'),
        emptyTitle: 'Oturum gerekli',
        emptyMessage: 'Bildirim tercihlerini düzenlemek için giriş yapmalısın.',
      );
    }

    final UstanomiColors c = context.colors;
    final bool busy = preview.prefsLoading || preview.prefsSaving;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: _settingsBackLeading(
          context,
          buttonKey: const Key('notif-099-back-arrow'),
        ),
        backgroundColor: c.bgPrimary,
        title: const Text('Bildirim tercihleri',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => _showInfoNote(
              context,
              'Bildirim tercihleri (Önizleme)',
              'Pazarlama izni işlem bildirimlerinden ayrı yönetilir. Bu önizlemede tercihler sunucuya kaydedilmez.',
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settingsNavBar(context),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: <Widget>[
                    if (preview.prefsError != null)
                      _syntheticErrorBanner(
                        context,
                        bannerKey: const Key('notif-099-error-banner'),
                        retryKey: const Key('notif-099-retry-btn'),
                        message: preview.prefsError!,
                        onRetry: () => ref
                            .read(syntheticSettingsPreviewProvider.notifier)
                            .retryPrefsLoad(),
                      ),
                    if (preview.prefsLoading)
                      const Padding(
                        key: Key('notif-099-loading'),
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else ...<Widget>[
                      Semantics(
                        header: true,
                        child: Text(
                          'İş bildirimleri',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _groupedSurfaceCard(
                        context,
                        children: <Widget>[
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-offers'),
                            label: 'Yeni teklifler',
                            value: _draft.newOffers,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(
                                    () => _draft = _draft.copyWith(newOffers: v)),
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-messages'),
                            label: 'Mesajlar',
                            value: _draft.messages,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(
                                    () => _draft = _draft.copyWith(messages: v)),
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-appointments'),
                            label: 'Randevu hatırlatmaları',
                            value: _draft.appointmentReminders,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(() => _draft =
                                    _draft.copyWith(appointmentReminders: v)),
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-payments'),
                            label: 'Ödeme ve itiraz sonuçları',
                            value: _draft.paymentAndDisputeResults,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(() => _draft =
                                    _draft.copyWith(
                                        paymentAndDisputeResults: v)),
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-followed-pros'),
                            label: 'Takip ettiğim ustalar',
                            value: _draft.followedPros,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(() =>
                                    _draft = _draft.copyWith(followedPros: v)),
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                          _switchRow(
                            context,
                            rowKey: const Key('notif-099-campaigns'),
                            label: 'Kampanya ve tanıtımlar',
                            value: _draft.campaignsAndPromos,
                            onChanged: busy
                                ? null
                                : (bool v) => setState(() => _draft =
                                    _draft.copyWith(campaignsAndPromos: v)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Pazarlama izni işlem bildirimlerinden ayrı yönetilir.',
                        key: const Key('notif-099-marketing-note'),
                        style: TextStyle(fontSize: 13, color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _primaryGoldCta(
                  context,
                  buttonKey: const Key('notif-099-save'),
                  label: preview.prefsSaving
                      ? 'Kaydediliyor...'
                      : 'Tercihleri kaydet',
                  onPressed: busy
                      ? null
                      : () {
                          ref
                              .read(syntheticSettingsPreviewProvider.notifier)
                              .setPrefs(_draft);
                          widget.onSaved?.call(_draft);
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop(_draft);
                          }
                        },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 100: Engellenenler — engel kaldırma açık bir kullanıcı işlemi gerektirir.
class BlockedUsersPreview100Screen extends ConsumerStatefulWidget {
  const BlockedUsersPreview100Screen({
    super.key,
    this.initialData,
    this.onUnblocked,
    this.onOpenSupport,
    this.onBackToSettings,
  });

  final BlockedUsers100Data? initialData;
  final ValueChanged<BlockedUserPreview100>? onUnblocked;
  final VoidCallback? onOpenSupport;
  final VoidCallback? onBackToSettings;

  @override
  ConsumerState<BlockedUsersPreview100Screen> createState() =>
      _BlockedUsersPreview100ScreenState();
}

class _BlockedUsersPreview100ScreenState
    extends ConsumerState<BlockedUsersPreview100Screen> {
  BlockedUsers100Data? _localOverride;
  String? _lastSessionKey;

  Future<void> _confirmUnblock(
    AuthState auth,
    BlockedUsers100Data current,
    BlockedUserPreview100 target,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: Key('blocked-100-confirm-dialog-${target.userId}'),
        title: Text('${target.displayName} engeli kaldırılsın mı?'),
        content: const Text(
          'Engel kaldırma açık bir onay gerektirir. Onaylarsan bu hesapla tekrar iletişim kurulabilir.',
        ),
        actions: <Widget>[
          TextButton(
            key: Key('blocked-100-cancel-${target.userId}'),
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: Key('blocked-100-confirm-btn-${target.userId}'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Engeli kaldır'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final BlockedUsers100Data? next = unblockUserExplicitly100(
      auth: auth,
      current: current,
      userId: target.userId,
      userConfirmed: true,
    );
    if (next != null) {
      setState(() => _localOverride = next);
      ref
          .read(syntheticSettingsPreviewProvider.notifier)
          .setBlockedData(next);
      widget.onUnblocked?.call(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool allowDemo = ref.watch(localSampleMediaProvider);
    final SyntheticSettingsPreviewState preview =
        ref.watch(syntheticSettingsPreviewProvider);
    final String sessionKey = _authSessionKey098(auth);
    if (_lastSessionKey != null && _lastSessionKey != sessionKey) {
      _localOverride = null;
    }
    _lastSessionKey = sessionKey;

    if (!canAccessSettings098(auth)) {
      return _guardSettingsScaffold(
        context,
        title: 'Engellenenler',
        messageKey: const Key('blocked-100-auth-guard'),
        emptyTitle: 'Oturum gerekli',
        emptyMessage: 'Engellenen hesapları görmek için giriş yapmalısın.',
      );
    }

    final BlockedUsers100Data data = widget.initialData ??
        _localOverride ??
        preview.blockedData ??
        (allowDemo
            ? BlockedUsers100Data.demo()
            : const BlockedUsers100Data(users: <BlockedUserPreview100>[]));

    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: _settingsBackLeading(
          context,
          buttonKey: const Key('blocked-100-back-arrow'),
          onFallback: widget.onBackToSettings,
        ),
        backgroundColor: c.bgPrimary,
        title: const Text('Engellenenler',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => _showInfoNote(
              context,
              'Engellenenler (Önizleme)',
              'Engel kaldırma açık bir kullanıcı işlemi gerektirir. Bu önizlemede gerçek engelleme durumu değiştirilmez.',
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settingsNavBar(context),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: <Widget>[
                    if (preview.blockedError != null)
                      _syntheticErrorBanner(
                        context,
                        bannerKey: const Key('blocked-100-error-banner'),
                        retryKey: const Key('blocked-100-retry-btn'),
                        message: preview.blockedError!,
                        onRetry: () => ref
                            .read(syntheticSettingsPreviewProvider.notifier)
                            .retryBlockedLoad(),
                      ),
                    Semantics(
                      header: true,
                      child: Text(
                        'Engellediğin hesaplar',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (preview.blockedLoading)
                      const Padding(
                        key: Key('blocked-100-loading'),
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      _groupedSurfaceCard(
                        context,
                        children: <Widget>[
                          if (data.users.isEmpty)
                            Padding(
                              key: const Key('blocked-100-empty'),
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'Engellenmiş hesap yok.',
                                style:
                                    TextStyle(fontSize: 14, color: c.textMuted),
                              ),
                            )
                          else
                            for (int i = 0;
                                i < data.users.length;
                                i++) ...<Widget>[
                              if (i > 0)
                                Divider(height: 1, color: c.borderSubtle),
                              Semantics(
                                button: true,
                                label:
                                    '${data.users[i].displayName}, Engeli kaldır',
                                child: InkWell(
                                  key: Key(
                                      'blocked-100-user-${data.users[i].userId}'),
                                  onTap: () => _confirmUnblock(
                                      auth, data, data.users[i]),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 14),
                                    child: Row(
                                      children: <Widget>[
                                        CircleAvatar(
                                          radius: 22,
                                          backgroundColor: c.bgElevated,
                                          backgroundImage:
                                              data.users[i].avatarAsset != null
                                                  ? AssetImage(data
                                                      .users[i].avatarAsset!)
                                                  : null,
                                          child:
                                              data.users[i].avatarAsset == null
                                                  ? Text(
                                                      data.users[i].displayName
                                                          .substring(0, 1),
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: c.textPrimary,
                                                      ),
                                                    )
                                                  : null,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(
                                                data.users[i].displayName,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                  color: c.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Engeli kaldır',
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    color: c.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(Icons.chevron_right_rounded,
                                            color: c.textMuted),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          if (data.hasOngoingJobSupport) ...<Widget>[
                            Divider(height: 1, color: c.borderSubtle),
                            _settingsNavRow(
                              context,
                              rowKey: const Key('blocked-100-support-row'),
                              icon: Icons.info_outline_rounded,
                              title: 'Devam eden işin varsa',
                              subtitle: 'Destek ekibi üzerinden takip et.',
                              onTap: widget.onOpenSupport ??
                                  () => _showInfoNote(
                                        context,
                                        'Destek',
                                        'Engelleme sürmekte olan işin belgelerini silmez. Destek ekibi üzerinden takip edebilirsin.',
                                      ),
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _primaryGoldCta(
                  context,
                  buttonKey: const Key('blocked-100-back-settings'),
                  label: 'Ayarlara dön',
                  onPressed: widget.onBackToSettings ??
                      () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          GoRouter.maybeOf(context)?.go(kSettingsPreviewPath);
                        }
                      },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 101: Hesap değiştir — hesap değiştiğinde önceki hesabın özel verileri temizlenir.
Future<AccountSwitch101Result?> showAccountSwitch101Sheet(
  BuildContext context, {
  List<DeviceAccount101>? accounts,
  ValueListenable<int>? sessionEpoch,
  VoidCallback? onAddAccount,
}) {
  return showModalBottomSheet<AccountSwitch101Result>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _AccountSwitch101SheetBody(
      initialAccounts: accounts,
      sessionEpoch: sessionEpoch,
      onAddAccount: onAddAccount,
    ),
  );
}

class _AccountSwitch101SheetBody extends ConsumerStatefulWidget {
  const _AccountSwitch101SheetBody({
    required this.initialAccounts,
    required this.sessionEpoch,
    required this.onAddAccount,
  });

  final List<DeviceAccount101>? initialAccounts;
  final ValueListenable<int>? sessionEpoch;
  final VoidCallback? onAddAccount;

  @override
  ConsumerState<_AccountSwitch101SheetBody> createState() =>
      _AccountSwitch101SheetBodyState();
}

class _AccountSwitch101SheetBodyState
    extends ConsumerState<_AccountSwitch101SheetBody> {
  String? _openedSessionKey;
  int? _openedEpoch;

  @override
  void initState() {
    super.initState();
    _openedEpoch = widget.sessionEpoch?.value;
    widget.sessionEpoch?.addListener(_onEpochChanged);
  }

  @override
  void dispose() {
    widget.sessionEpoch?.removeListener(_onEpochChanged);
    super.dispose();
  }

  void _onEpochChanged() {
    if (!mounted) return;
    if (widget.sessionEpoch?.value != _openedEpoch &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool allowDemo = ref.watch(localSampleMediaProvider);
    final SyntheticSettingsPreviewState preview =
        ref.watch(syntheticSettingsPreviewProvider);
    final String currentKey = _authSessionKey098(auth);
    if (_openedSessionKey != null && _openedSessionKey != currentKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
    _openedSessionKey ??= currentKey;

    final List<DeviceAccount101> accounts = widget.initialAccounts ??
        preview.accounts ??
        (allowDemo
            ? DeviceAccount101.demoList()
            : auth.user != null
                ? <DeviceAccount101>[
                    DeviceAccount101(
                      userId: auth.user!.id,
                      displayName: auth.user!.displayName.isNotEmpty
                          ? auth.user!.displayName
                          : '@${auth.user!.handle}',
                      roleLabel: auth.user!.isPro ? 'Usta' : 'Müşteri',
                      isActive: true,
                    ),
                  ]
                : const <DeviceAccount101>[]);

    final UstanomiColors c = context.colors;
    return Container(
      key: const Key('account-switch-101-sheet'),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: FocusTraversalGroup(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  'Hesap değiştir',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Bu cihazdaki hesaplar',
                style: TextStyle(fontSize: 14, color: c.textMuted),
              ),
              const SizedBox(height: 16),
              if (preview.switchError != null)
                _syntheticErrorBanner(
                  context,
                  bannerKey: const Key('account-101-error-banner'),
                  retryKey: const Key('account-101-retry-btn'),
                  message: preview.switchError!,
                  onRetry: () => ref
                      .read(syntheticSettingsPreviewProvider.notifier)
                      .simulateSwitchError(null),
                ),
              _groupedSurfaceCard(
                context,
                children: <Widget>[
                  for (int i = 0; i < accounts.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, color: c.borderSubtle),
                    Semantics(
                      button: true,
                      label:
                          '${accounts[i].displayName}, ${accounts[i].isActive ? '${accounts[i].roleLabel} Etkin' : accounts[i].roleLabel}',
                      child: InkWell(
                        key: Key('account-101-row-${accounts[i].userId}'),
                        onTap: () {
                          final AccountSwitch101Result? result =
                              switchAccountLocally101(
                            auth: auth,
                            accounts: accounts,
                            targetUserId: accounts[i].userId,
                          );
                          if (result != null) {
                            ref
                                .read(
                                    syntheticSettingsPreviewProvider.notifier)
                                .applyAccountSwitch(result);
                          }
                          Navigator.of(context).pop(result);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          child: Row(
                            children: <Widget>[
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: c.bgElevated,
                                backgroundImage: accounts[i].avatarAsset != null
                                    ? AssetImage(accounts[i].avatarAsset!)
                                    : null,
                                child: accounts[i].avatarAsset == null
                                    ? Text(
                                        accounts[i]
                                            .displayName
                                            .substring(0, 1),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: c.textPrimary,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      accounts[i].displayName,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      accounts[i].isActive
                                          ? '${accounts[i].roleLabel} · Etkin'
                                          : accounts[i].roleLabel,
                                      style: TextStyle(
                                          fontSize: 13, color: c.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (accounts.isNotEmpty)
                    Divider(height: 1, color: c.borderSubtle),
                  _settingsNavRow(
                    context,
                    rowKey: const Key('account-101-add-account'),
                    icon: Icons.add_rounded,
                    title: 'Hesap ekle',
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onAddAccount?.call();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _primaryGoldCta(
                context,
                buttonKey: const Key('account-101-close'),
                label: 'Kapat',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 102: Hesap ekle — yeni kimlik doğrulamasıyla oturum başlatılır.
Future<void> showAddAccount102Sheet(
  BuildContext context, {
  ValueListenable<int>? sessionEpoch,
  VoidCallback? onPhoneSignIn,
  VoidCallback? onAppleSignIn,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext _) => _AddAccount102SheetBody(
      sessionEpoch: sessionEpoch,
      onPhoneSignIn: onPhoneSignIn,
      onAppleSignIn: onAppleSignIn,
    ),
  );
}

class _AddAccount102SheetBody extends ConsumerStatefulWidget {
  const _AddAccount102SheetBody({
    required this.sessionEpoch,
    required this.onPhoneSignIn,
    required this.onAppleSignIn,
  });

  final ValueListenable<int>? sessionEpoch;
  final VoidCallback? onPhoneSignIn;
  final VoidCallback? onAppleSignIn;

  @override
  ConsumerState<_AddAccount102SheetBody> createState() =>
      _AddAccount102SheetBodyState();
}

class _AddAccount102SheetBodyState
    extends ConsumerState<_AddAccount102SheetBody> {
  String? _openedSessionKey;
  int? _openedEpoch;

  @override
  void initState() {
    super.initState();
    _openedEpoch = widget.sessionEpoch?.value;
    widget.sessionEpoch?.addListener(_onEpochChanged);
  }

  @override
  void dispose() {
    widget.sessionEpoch?.removeListener(_onEpochChanged);
    super.dispose();
  }

  void _onEpochChanged() {
    if (!mounted) return;
    if (widget.sessionEpoch?.value != _openedEpoch &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final String currentKey = _authSessionKey098(auth);
    if (_openedSessionKey != null && _openedSessionKey != currentKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
    _openedSessionKey ??= currentKey;

    final UstanomiColors c = context.colors;
    return Container(
      key: const Key('add-account-102-sheet'),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: FocusTraversalGroup(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  'Hesap ekle',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Yeni hesap ayrı bir oturum açılır.',
                style: TextStyle(fontSize: 14, color: c.textMuted),
              ),
              const SizedBox(height: 16),
              _groupedSurfaceCard(
                context,
                children: <Widget>[
                  _settingsNavRow(
                    context,
                    rowKey: const Key('add-account-102-phone'),
                    icon: Icons.smartphone_rounded,
                    title: 'Telefonla giriş yap',
                    onTap: () {
                      Navigator.of(context).pop();
                      if (widget.onPhoneSignIn != null) {
                        widget.onPhoneSignIn!();
                      } else {
                        GoRouter.maybeOf(context)?.push('/login');
                      }
                    },
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  _settingsNavRow(
                    context,
                    rowKey: const Key('add-account-102-apple'),
                    icon: Icons.person_outline_rounded,
                    title: 'Apple ile giriş yap',
                    onTap: () {
                      Navigator.of(context).pop();
                      if (widget.onAppleSignIn != null) {
                        widget.onAppleSignIn!();
                      } else {
                        GoRouter.maybeOf(context)?.push('/login');
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _primaryGoldCta(
                context,
                buttonKey: const Key('add-account-102-back'),
                label: 'Hesaplara dön',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 103: Çıkış yapılsın mı? — çıkış yapma ile kalıcı hesap silme farklı işlemlerdir.
Future<bool?> showLogoutConfirm103Dialog(
  BuildContext context, {
  ValueListenable<int>? sessionEpoch,
  VoidCallback? onConfirmed,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext _) => _LogoutConfirm103DialogBody(
      sessionEpoch: sessionEpoch,
      onConfirmed: onConfirmed,
    ),
  );
}

class _LogoutConfirm103DialogBody extends ConsumerStatefulWidget {
  const _LogoutConfirm103DialogBody({
    required this.sessionEpoch,
    required this.onConfirmed,
  });

  final ValueListenable<int>? sessionEpoch;
  final VoidCallback? onConfirmed;

  @override
  ConsumerState<_LogoutConfirm103DialogBody> createState() =>
      _LogoutConfirm103DialogBodyState();
}

class _LogoutConfirm103DialogBodyState
    extends ConsumerState<_LogoutConfirm103DialogBody> {
  String? _openedSessionKey;
  int? _openedEpoch;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _openedEpoch = widget.sessionEpoch?.value;
    widget.sessionEpoch?.addListener(_onEpochChanged);
  }

  @override
  void dispose() {
    widget.sessionEpoch?.removeListener(_onEpochChanged);
    super.dispose();
  }

  void _onEpochChanged() {
    if (!mounted) return;
    if (widget.sessionEpoch?.value != _openedEpoch &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool allowDemo = ref.watch(localSampleMediaProvider);
    final String currentKey = _authSessionKey098(auth);
    if (_openedSessionKey != null && _openedSessionKey != currentKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        }
      });
    }
    _openedSessionKey ??= currentKey;

    final String rawName = auth.user?.displayName.trim() ?? '';
    final String accountName =
        (rawName.isNotEmpty && !(allowDemo && rawName == 'Siz'))
            ? rawName
            : (allowDemo ? 'Elif Kaya' : 'Aktif hesap');
    final String roleLabel = auth.user?.isPro == true ? 'Usta' : 'Müşteri';

    final bool light = Theme.of(context).brightness == Brightness.light;
    final UstanomiColors c = context.colors;
    return Dialog(
      key: const Key('logout-103-dialog'),
      alignment: const Alignment(0, -0.05),
      backgroundColor: c.bgSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: FocusTraversalGroup(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: light
                        ? const Color(0xFFFBEAE7)
                        : c.accentCoral.withValues(alpha: 0.14),
                  ),
                  child: Icon(Icons.info_outline_rounded,
                      color: c.accentCoral, size: 24),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Çıkış yapılsın mı?',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Bu cihazdaki oturumun sona erecek.',
                style: TextStyle(fontSize: 13.5, color: c.textMuted),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: c.bgElevated,
                    backgroundImage:
                        allowDemo ? const AssetImage(_kElifPhotoAsset) : null,
                    child: !allowDemo
                        ? Text(accountName.substring(0, 1),
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary))
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          accountName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          roleLabel,
                          style: TextStyle(fontSize: 13, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: c.borderSubtle),
              _dialogNavRow(
                context,
                rowKey: const Key('logout-103-cancel'),
                icon: Icons.arrow_back_rounded,
                title: 'Vazgeç',
                autofocus: true,
                onTap: () => Navigator.of(context).pop(false),
              ),
              const SizedBox(height: 10),
              _destructiveCoralCta(
                context,
                buttonKey: const Key('logout-103-confirm'),
                label: 'Çıkış yap',
                onPressed: _confirming
                    ? null
                    : () {
                        setState(() => _confirming = true);
                        Navigator.of(context).pop(true);
                        widget.onConfirmed?.call();
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 104: Hesabını sil — kalıcı silme talebi başlatma onayı (`104 → 105`).
Future<bool?> showDeleteAccount104Sheet(
  BuildContext context, {
  ValueListenable<int>? sessionEpoch,
  VoidCallback? onRetentionTerms,
  VoidCallback? onCheckOpenJobs,
  Future<DeleteRequestReceipt105?> Function()? onSubmitDeleteRequest,
  ValueChanged<DeleteRequestReceipt105>? onProceed,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext _) => _DeleteAccount104DialogBody(
      sessionEpoch: sessionEpoch,
      onRetentionTerms: onRetentionTerms,
      onCheckOpenJobs: onCheckOpenJobs,
      onSubmitDeleteRequest: onSubmitDeleteRequest,
      onProceed: onProceed,
    ),
  );
}

class _DeleteAccount104DialogBody extends ConsumerStatefulWidget {
  const _DeleteAccount104DialogBody({
    required this.sessionEpoch,
    required this.onRetentionTerms,
    required this.onCheckOpenJobs,
    required this.onSubmitDeleteRequest,
    required this.onProceed,
  });

  final ValueListenable<int>? sessionEpoch;
  final VoidCallback? onRetentionTerms;
  final VoidCallback? onCheckOpenJobs;
  final Future<DeleteRequestReceipt105?> Function()? onSubmitDeleteRequest;
  final ValueChanged<DeleteRequestReceipt105>? onProceed;

  @override
  ConsumerState<_DeleteAccount104DialogBody> createState() =>
      _DeleteAccount104DialogBodyState();
}

class _DeleteAccount104DialogBodyState
    extends ConsumerState<_DeleteAccount104DialogBody> {
  String? _openedSessionKey;
  int? _openedEpoch;
  String? _blockerError;
  String? _serverRequiredError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _openedEpoch = widget.sessionEpoch?.value;
    widget.sessionEpoch?.addListener(_onEpochChanged);
  }

  @override
  void dispose() {
    widget.sessionEpoch?.removeListener(_onEpochChanged);
    super.dispose();
  }

  void _onEpochChanged() {
    if (!mounted) return;
    if (widget.sessionEpoch?.value != _openedEpoch &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _handleProceed(SyntheticSettingsPreviewState preview) async {
    if (_submitting) return;
    if (preview.deleteBlockedByEscrow) {
      setState(() => _blockerError =
          'Açık iş veya bekleyen ödeme varken silme talebi başlatılamaz (Önizleme 409).');
      return;
    }
    if (widget.onSubmitDeleteRequest == null) {
      setState(() => _serverRequiredError =
          'Sunucu yanıtı olmadan silme talebi başarı kodu üretilmez. Gerçek silme onayı olmadan 105 ekranına geçilmez.');
      return;
    }
    setState(() {
      _submitting = true;
      _blockerError = null;
      _serverRequiredError = null;
    });
    DeleteRequestReceipt105? receipt;
    try {
      receipt = await widget.onSubmitDeleteRequest!();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverRequiredError = e.message);
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _serverRequiredError =
          'Sunucu yanıtı alınamadı. Lütfen tekrar deneyin.');
      return;
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
    if (!mounted) return;
    if (!hasServerConfirmedDeleteTicket105(receipt)) {
      setState(() => _serverRequiredError = receipt?.serverMessage ??
          'Sunucudan doğrulanmış bir silme talebi numarası alınamadı.');
      return;
    }
    Navigator.of(context).pop(true);
    widget.onProceed?.call(receipt!);
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final SyntheticSettingsPreviewState preview =
        ref.watch(syntheticSettingsPreviewProvider);
    final String currentKey = _authSessionKey098(auth);
    if (_openedSessionKey != null && _openedSessionKey != currentKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(false);
        }
      });
    }
    _openedSessionKey ??= currentKey;

    final bool light = Theme.of(context).brightness == Brightness.light;
    final UstanomiColors c = context.colors;
    return Dialog(
      key: const Key('delete-104-dialog'),
      alignment: const Alignment(0, -0.05),
      backgroundColor: c.bgSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: FocusTraversalGroup(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: light
                        ? const Color(0xFFFBEAE7)
                        : c.accentCoral.withValues(alpha: 0.14),
                  ),
                  child: Icon(Icons.info_outline_rounded,
                      color: c.accentCoral, size: 24),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Hesabını sil',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Kayıtların silinmesini talep edebilirsin. Saklanması gereken kayıtlar için bilgi verilir.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: c.textMuted,
                ),
              ),
              if (_blockerError != null) ...<Widget>[
                const SizedBox(height: 10),
                _syntheticErrorBanner(
                  context,
                  bannerKey: const Key('delete-104-blocker-error'),
                  retryKey: const Key('delete-104-clear-blocker'),
                  message: _blockerError!,
                  onRetry: () {
                    setState(() => _blockerError = null);
                    ref
                        .read(syntheticSettingsPreviewProvider.notifier)
                        .simulateDeleteBlocked409(false);
                  },
                ),
              ],
              if (_serverRequiredError != null) ...<Widget>[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Container(
                    key: const Key('delete-104-server-required-error'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: c.accentCoral.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: c.accentCoral.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      _serverRequiredError!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _dialogNavRow(
                context,
                rowKey: const Key('delete-104-terms'),
                icon: Icons.description_outlined,
                title: 'Saklama ve silme koşulları',
                onTap: widget.onRetentionTerms ??
                    () => GoRouter.maybeOf(context)?.push('/legal/kvkk'),
              ),
              Divider(height: 1, color: c.borderSubtle),
              _dialogNavRow(
                context,
                rowKey: const Key('delete-104-open-jobs'),
                icon: Icons.build_outlined,
                title: 'Açık işlerimi kontrol et',
                onTap: widget.onCheckOpenJobs ??
                    () => GoRouter.maybeOf(context)?.push('/jobs'),
              ),
              Divider(height: 1, color: c.borderSubtle),
              _dialogNavRow(
                context,
                rowKey: const Key('delete-104-cancel'),
                icon: Icons.arrow_back_rounded,
                title: 'Vazgeç',
                autofocus: true,
                onTap: () => Navigator.of(context).pop(false),
              ),
              const SizedBox(height: 10),
              _destructiveCoralCta(
                context,
                buttonKey: const Key('delete-104-proceed'),
                label:
                    _submitting ? 'Kontrol ediliyor...' : 'Silme talebine devam et',
                onPressed: _submitting ? null : () => _handleProceed(preview),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 105: Silme talebin alındı — yalnız sunucudan doğrulanmış yanıt geldiğinde
/// talep kodunu gösterir; aksi halde sahte başarı ID'si (`HS-142` vb.) üretmez.
class DeleteRequestReceived105Screen extends ConsumerWidget {
  const DeleteRequestReceived105Screen({
    super.key,
    this.requestCode,
    this.serverConfirmed = false,
    this.serverMessage,
    this.onBack,
    this.onOpenScope,
    this.onOpenSupport,
    this.onBackToLogin,
  });

  final String? requestCode;
  final bool serverConfirmed;
  final String? serverMessage;
  final VoidCallback? onBack;
  final VoidCallback? onOpenScope;
  final VoidCallback? onOpenSupport;
  final VoidCallback? onBackToLogin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool light = Theme.of(context).brightness == Brightness.light;
    final UstanomiColors c = context.colors;
    final bool verified = hasServerConfirmedDeleteTicket105(
      DeleteRequestReceipt105(
        serverConfirmed: serverConfirmed,
        requestCode: requestCode,
        serverMessage: serverMessage,
      ),
    );
    final String summaryText = verified
        ? 'Talep ${requestCode!.trim()}. Durumu doğrulanmış iletişim kanalından bildireceğiz.'
        : (serverMessage?.trim().isNotEmpty == true
            ? serverMessage!.trim()
            : 'Sunucudan doğrulanmış bir silme talebi numarası alınmadı. Gerçek onay olmadan başarı kodu gösterilmez.');

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: _settingsBackLeading(
          context,
          buttonKey: const Key('delete-105-back-arrow'),
          onFallback: onBack ??
              () {
                final GoRouter? router = GoRouter.maybeOf(context);
                if (canAccessSettings098(auth)) {
                  router?.go(kSettingsPreviewPath);
                } else {
                  router?.go('/login');
                }
              },
        ),
        titleSpacing: 0,
        backgroundColor: c.bgPrimary,
        title: const Text('Silme talebin alındı',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => _showInfoNote(
              context,
              'Silme talebi (Önizleme)',
              'Talep alındı bilgisi, bütün verilerin o anda silindiği anlamına gelmez. Bu önizlemede gerçek hesap silme isteği gönderilmez.',
            ),
          ),
        ],
      ),
      bottomNavigationBar: _settingsNavBar(context),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                  children: <Widget>[
                    Center(
                      child: Semantics(
                        label: verified
                            ? 'Talep alındı'
                            : 'Sunucu yanıtı bekleniyor',
                        child: Container(
                          key: Key(verified
                              ? 'delete-105-confirmed-badge'
                              : 'delete-105-unconfirmed-guard'),
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: verified
                                ? (light
                                    ? const Color(0xFFE3F5EB)
                                    : c.accentSecondary.withValues(alpha: 0.16))
                                : (light
                                    ? const Color(0xFFFBEAE7)
                                    : c.accentCoral.withValues(alpha: 0.14)),
                          ),
                          child: Icon(
                            verified
                                ? Icons.check_rounded
                                : Icons.info_outline_rounded,
                            size: 30,
                            color: verified ? c.accentSecondary : c.accentCoral,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      summaryText,
                      key: const Key('delete-105-summary'),
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: c.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _groupedSurfaceCard(
                      context,
                      children: <Widget>[
                        Semantics(
                          button: true,
                          label: 'Saklama kapsamı',
                          child: InkWell(
                            key: const Key('delete-105-scope'),
                            onTap: onOpenScope ??
                                () => _showInfoNote(
                                      context,
                                      'Saklama kapsamı (Önizleme)',
                                      'Talep alındı bilgisi, bütün verilerin o anda silindiği anlamına gelmez. Ödeme ve uyuşmazlık kayıtları yasal süre boyunca korunur; bu önizlemede gerçek silme başlatılmaz.',
                                    ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 58),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 15),
                                child: Row(
                                  children: <Widget>[
                                    Icon(Icons.description_outlined,
                                        size: 21, color: c.textMuted),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        'Saklama kapsamı',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        Semantics(
                          button: true,
                          label: 'Destek',
                          child: InkWell(
                            key: const Key('delete-105-support'),
                            onTap: onOpenSupport ??
                                () => _showInfoNote(
                                      context,
                                      'Destek',
                                      'Silme talebinizle ilgili sorular için destek ekibiyle iletişime geçebilirsiniz.',
                                    ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 58),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 15),
                                child: Row(
                                  children: <Widget>[
                                    Icon(Icons.chat_bubble_outline_rounded,
                                        size: 21, color: c.textMuted),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        'Destek',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SizedBox(
                  height: 48,
                  child: _primaryGoldCta(
                    context,
                    buttonKey: const Key('delete-105-login'),
                    label: 'Giriş ekranına dön',
                    onPressed: onBackToLogin ??
                        () async {
                          final GoRouter? router = GoRouter.maybeOf(context);
                          if (verified) {
                            await _endPreviewSessionSafely(ref);
                          }
                          router?.go('/login');
                        },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which `101–104` modal overlay to render over the profile backdrop route.
enum SettingsModalKind101To104 {
  accountSwitch,
  addAccount,
  logout,
  deleteAccount,
}

/// Auth-guarded synthetic preview host matching `ONAYLI 101–104` Profil backdrop
/// (`Emre Yılmaz`, `Dolap montajı`, `Ayşe Demir` in demo mode; no nav bar).
class SettingsModalBackdropPreviewScreen extends ConsumerStatefulWidget {
  const SettingsModalBackdropPreviewScreen({
    super.key,
    required this.kind,
  });

  final SettingsModalKind101To104 kind;

  @override
  ConsumerState<SettingsModalBackdropPreviewScreen> createState() =>
      _SettingsModalBackdropPreviewScreenState();
}

class _SettingsModalBackdropPreviewScreenState
    extends ConsumerState<SettingsModalBackdropPreviewScreen> {
  final ValueNotifier<int> _sessionEpoch = ValueNotifier<int>(0);
  bool _launched = false;
  String? _lastSessionKey;

  @override
  void dispose() {
    _sessionEpoch.dispose();
    super.dispose();
  }

  void _openTargetModal() {
    if (!mounted) return;
    switch (widget.kind) {
      case SettingsModalKind101To104.accountSwitch:
        showAccountSwitch101Sheet(
          context,
          sessionEpoch: _sessionEpoch,
          onAddAccount: () {
            GoRouter.maybeOf(context)?.push(kSettingsPreviewAddAccountPath);
          },
        );
      case SettingsModalKind101To104.addAccount:
        showAddAccount102Sheet(
          context,
          sessionEpoch: _sessionEpoch,
        );
      case SettingsModalKind101To104.logout:
        showLogoutConfirm103Dialog(
          context,
          sessionEpoch: _sessionEpoch,
          onConfirmed: () async {
            final GoRouter? router = GoRouter.maybeOf(context);
            await _endPreviewSessionSafely(ref);
            if (!mounted) return;
            router?.go(kProfilePreviewGuestPath);
          },
        );
      case SettingsModalKind101To104.deleteAccount:
        showDeleteAccount104Sheet(
          context,
          sessionEpoch: _sessionEpoch,
          onProceed: (DeleteRequestReceipt105 receipt) {
            if (!hasServerConfirmedDeleteTicket105(receipt)) return;
            ref
                .read(syntheticSettingsPreviewProvider.notifier)
                .recordConfirmedDeleteReceipt(receipt);
            GoRouter.maybeOf(context)
                ?.push(kSettingsPreviewDeleteReceivedPath, extra: receipt);
          },
        );
    }
  }

  Widget _backdropRow(
    BuildContext context, {
    required String title,
    required String subtitle,
    String? assetPath,
  }) {
    final UstanomiColors c = context.colors;
    return Row(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 72,
            height: 72,
            child: assetPath != null
                ? Image.asset(assetPath, fit: BoxFit.cover)
                : ColoredBox(
                    color: c.bgElevated,
                    child: Center(
                      child: Text(
                        title.substring(0, 1),
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(fontSize: 14, color: c.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool allowDemo = ref.watch(localSampleMediaProvider);
    final String sessionKey = _authSessionKey098(auth);
    if (_lastSessionKey != null && _lastSessionKey != sessionKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sessionEpoch.value++;
      });
    }
    _lastSessionKey = sessionKey;

    if (!canAccessSettings098(auth)) {
      return _guardSettingsScaffold(
        context,
        title: 'Profil',
        messageKey: const Key('settings-modal-backdrop-auth-guard'),
        emptyTitle: 'Oturum gerekli',
        emptyMessage: 'Bu önizleme için aktif oturum gereklidir.',
      );
    }

    if (!_launched) {
      _launched = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openTargetModal();
      });
    }

    final UstanomiColors c = context.colors;
    final String headerName = allowDemo
        ? 'Emre Yılmaz'
        : (auth.user?.displayName.trim().isNotEmpty == true
            ? auth.user!.displayName.trim()
            : 'Profil');
    final String headerSub = allowDemo
        ? 'Selçuklu, Konya'
        : (auth.user?.isPro == true ? 'Usta hesabı' : 'Müşteri hesabı');

    return Scaffold(
      key: const Key('settings-modal-backdrop-scaffold'),
      backgroundColor: c.bgPrimary,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            Text(
              'Profil',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 20),
            _backdropRow(
              context,
              title: headerName,
              subtitle: headerSub,
              assetPath: allowDemo ? _kEmreAvatarAsset : null,
            ),
            if (allowDemo) ...<Widget>[
              const SizedBox(height: 18),
              _backdropRow(
                context,
                title: 'Dolap montajı',
                subtitle: '2.500 TL',
                assetPath: _kDolapPhotoAsset,
              ),
              const SizedBox(height: 18),
              _backdropRow(
                context,
                title: 'Ayşe Demir',
                subtitle: 'Pastacı',
                assetPath: _kAysePhotoAsset,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
