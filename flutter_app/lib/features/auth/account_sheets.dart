import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'auth_controller.dart';
import 'phone.dart';
import 'saved_accounts.dart';

const String kLogoutQuestion = 'Çıkmak istediğinizden emin misiniz?';

/// TikTok-style confirmation: "Hesap değiştir" / "Çıkış yap" / "İptal".
Future<void> showLogoutSheet(BuildContext context, WidgetRef ref) async {
  final String? choice = await showModalBottomSheet<String>(
    context: context,
    builder: (BuildContext sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: Text(kLogoutQuestion,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
        ),
        const Divider(height: 1),
        _SheetAction(
            label: 'Hesap değiştir',
            onTap: () => Navigator.of(sheet).pop('switch')),
        const Divider(height: 1),
        _SheetAction(
            key: const Key('logout-confirm'),
            label: 'Çıkış yap',
            color: context.colors.accentCoral,
            onTap: () => Navigator.of(sheet).pop('logout')),
        const Divider(height: 8, thickness: 8),
        _SheetAction(label: 'İptal', onTap: () => Navigator.of(sheet).pop()),
      ]),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'switch') {
    await showAccountSwitcher(context, ref);
  } else if (choice == 'logout') {
    await ref.read(authControllerProvider.notifier).logout();
  }
}

/// Accounts signed in on this device; tap one to switch, or add another. The
/// sheet only returns the choice; acting on it uses the caller's [context],
/// which (unlike the sheet's) is still mounted afterwards.
Future<void> showAccountSwitcher(BuildContext context, WidgetRef ref) async {
  final Object? choice = await showModalBottomSheet<Object>(
    context: context,
    builder: (BuildContext sheet) => const _AccountSwitcher(),
  );
  if (!context.mounted) return;
  final AuthController auth = ref.read(authControllerProvider.notifier);
  if (choice is int) {
    await auth.switchAccount(choice);
  } else if (choice == _kAddAccount) {
    final int? previous = ref.read(authControllerProvider).user?.id;
    await auth.addAccount();
    if (!context.mounted) return;
    await context.push('/login');
    // Backed out of the sign-in page without signing in: put the account
    // they left back, so "Hesap ekle" never ends as an accidental sign-out.
    if (previous != null &&
        context.mounted &&
        !ref.read(authControllerProvider).isLoggedIn) {
      await auth.switchAccount(previous);
    }
  }
}

const String _kAddAccount = 'add';

class _AccountSwitcher extends ConsumerWidget {
  const _AccountSwitcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int? currentId = ref.watch(authControllerProvider).user?.id;
    final List<SavedAccount> accounts =
        ref.watch(savedAccountsProvider).value ?? const <SavedAccount>[];
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Row(children: <Widget>[
            const Expanded(
              child: Text('Hesap değiştir',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: 'Kapat',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ]),
        ),
        for (final SavedAccount a in accounts)
          ListTile(
            leading: CircleAvatar(
              backgroundColor: context.colors.bgElevated,
              child: Text(
                  a.user.displayName.isEmpty
                      ? '?'
                      : a.user.displayName.characters.first.toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            title: Text(a.user.displayName),
            subtitle: a.phone == null || a.phone!.isEmpty
                ? null
                : Text(maskTrMobile(a.phone!)),
            trailing: a.user.id == currentId
                ? Icon(Icons.check,
                    key: const Key('current-account'),
                    color: context.colors.accentCoral)
                : null,
            onTap: () => Navigator.of(context).pop(a.user.id),
          ),
        ListTile(
          leading: CircleAvatar(
            backgroundColor: context.colors.bgElevated,
            child: const Icon(Icons.add),
          ),
          title: const Text('Hesap ekle'),
          onTap: () => Navigator.of(context).pop(_kAddAccount),
        ),
        const SizedBox(height: 8),
      ]),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction(
      {super.key, required this.label, required this.onTap, this.color});
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(label,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700, color: color)),
          ),
        ),
      );
}
