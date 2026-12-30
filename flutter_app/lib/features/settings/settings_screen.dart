import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../stories/close_friends_screen.dart' show kCloseFriendsPath;
import '../../app/theme.dart';
import '../../app/theme_mode.dart';
import '../../app/ui_catalog.dart';
import '../../core/network/api_client.dart';
import '../auth/account_sheets.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_feedback.dart';
import '../gifts/post_gifts.dart' show kGiftsEnabled;
import '../legal/legal_texts.dart';
import '../live/live_gifts.dart' show kLiveGiftsPath, kLiveGiftsTitle;
import '../pro_onboarding/payout_profile_screen.dart';
import '../profile/account_repository.dart';
import 'notification_prefs.dart';

const String kSettingsTitle = 'Ayarlar ve gizlilik';
const String kSettingsPath = '/settings';

/// "Ayarlar ve gizlilik" (☰ on the profile). Only entries that work are
/// listed; guests still reach the legal texts and support.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool demo = !ref.read(apiClientProvider).isConfigured;

    return Scaffold(
      appBar: AppBar(
          title: const Text(kSettingsTitle),
          backgroundColor: context.colors.bgPrimary),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: <Widget>[
          if (auth.isLoggedIn && auth.user != null) ...<Widget>[
            const _Header('Hesap'),
            _Item(Icons.person_outline, 'Profili düzenle',
                onTap: () => context.push('/profile/edit')),
            if (auth.user!.isPro)
              _Item(Icons.account_balance_outlined, 'Ödeme bilgileri',
                  onTap: () => context.push(kPayoutProfilePathRoute))
            else if (auth.user!.canApplyForPro)
              _Item(Icons.workspace_premium_outlined, 'Uzman hesabına geç',
                  onTap: () => context.push('/become-pro')),
            const _Header('Gizlilik'),
            _Item(Icons.stars_rounded, 'Yakın Arkadaşlar',
                onTap: () => context.push(kCloseFriendsPath)),
            _Item(Icons.block, 'Engellenen hesaplar',
                onTap: () => context.push('/profile/blocked')),
            const FeedPersonalTile(),
            const _Header('Aktivite'),
            if (kGiftsEnabled)
              _Item(Icons.card_giftcard_rounded, kLiveGiftsTitle,
                  onTap: () => context.push(kLiveGiftsPath)),
            _Item(Icons.notifications_none, 'Bildirimler',
                onTap: () => context.push('/notifications')),
            _Item(Icons.tune, kNotifPrefsTitle,
                onTap: () => context.push(kNotifPrefsPath)),
          ],
          if (ref.watch(lightThemeAvailableProvider)) ...<Widget>[
            const _Header('Görünüm'),
            const ThemeModeTile(),
          ],
          const _Header('Destek ve hakkında'),
          _Item(Icons.support_agent, 'Destek ekibine yaz',
              subtitle: kSupportEmail, onTap: () => _copySupport(context)),
          for (final LegalDoc d in kLegalDocs)
            _Item(Icons.description_outlined, d.title,
                onTap: () => context.push('/legal/${d.slug}')),
          if (!kReleaseMode)
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('Sunucu'),
              subtitle: Text(demo ? 'Demo modu (çevrimdışı içerik)' : kApiBase),
            ),
          if (auth.isLoggedIn) ...<Widget>[
            const _Header('Giriş'),
            _Item(Icons.switch_account_outlined, 'Hesap değiştir',
                onTap: () => showAccountSwitcher(context, ref)),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Çıkış yap'),
              onTap: () => showLogoutSheet(context, ref),
            ),
            ListTile(
              leading: Icon(Icons.delete_forever_outlined,
                  color: context.colors.accentCoral),
              title: Text('Hesabımı sil',
                  style: TextStyle(color: context.colors.accentCoral)),
              subtitle: const Text('Kalıcıdır, geri alınamaz.'),
              onTap: () => _deleteAccount(context, ref),
            ),
          ],
          // Debug builds only; last, so nothing above it moves.
          if (kDebugMode) ...<Widget>[
            const _Header('Geliştirici'),
            _Item(Icons.widgets_outlined, kUiCatalogTitle,
                onTap: () => context.push(kUiCatalogPath)),
          ],
        ],
      ),
    );
  }

  Future<void> _copySupport(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: kSupportEmail));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Destek e-posta adresi kopyalandı: $kSupportEmail')));
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => const _DeleteAccountDialog(),
    );
    if (ok != true || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    final GoRouter? router = GoRouter.maybeOf(context);
    try {
      final String msg =
          await ref.read(accountRepositoryProvider).deleteAccount();
      await ref.read(authControllerProvider.notifier).logout();
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      // The account is gone: its settings page has nothing left to show.
      // Home is '/feed'; the app has no '/' route.
      router?.go('/feed');
    } on ApiException catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    } on Object {
      messenger.showSnackBar(SnackBar(
          content: const Text('Hesap silinemedi. Lütfen tekrar deneyin.'),
          backgroundColor: errorColor));
    }
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text,
            style: TextStyle(
                color: context.colors.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w700)),
      );
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, {required this.onTap, this.subtitle});
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: onTap,
      );
}

/// Explicit confirmation: the user must tick the checkbox before deleting.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hesabınız silinsin mi?'),
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
                'Profiliniz, talepleriniz ve kimlik verileriniz kalıcı olarak silinir. '
                'Bekleyen bir ödeme varsa önce işi tamamlamalısın. Ödemen iş onaylanana kadar PayTR\'de bekler.'),
            const SizedBox(height: 12),
            CheckboxListTile(
              value: _understood,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Bu işlemin geri alınamayacağını anladım.'),
              onChanged: (bool? v) => setState(() => _understood = v ?? false),
            ),
          ]),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç')),
        FilledButton(
          onPressed: _understood ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(
              backgroundColor: context.colors.accentCoral),
          child: const Text('Kalıcı olarak sil'),
        ),
      ],
    );
  }
}
