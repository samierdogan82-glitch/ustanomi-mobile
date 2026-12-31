import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/floating_nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../legal/legal_texts.dart';
import 'auth_controller.dart';

/// UST-150 Ekran 006 — Hesabın askıda.
/// Full-screen notice shown (via router redirect) once the server answers
/// `ACCOUNT_SUSPENDED`.
class SuspendedScreen extends ConsumerWidget {
  const SuspendedScreen({super.key, this.reason});

  /// Overrides the reason kept in [AuthState] (tests, deep links).
  final String? reason;

  static const String title = 'Hesabın askıda';

  static final String supportEmail = kSupportEmail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final String text = reason ??
        ref.watch(authControllerProvider
            .select((AuthState s) => s.suspendedReason)) ??
        'Hesabındaki bir gönderi incelemeye alındı. Yeni teklif gönderemezsin.';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: IconButton(
          tooltip: 'Ziyaretçi olarak devam et',
          icon: const Icon(Icons.chevron_left_rounded, size: 28),
          onPressed: () =>
              ref.read(authControllerProvider.notifier).clearSuspension(),
        ),
        title: const Text(title),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              showDragHandle: true,
              builder: (_) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Text(
                    'Askıya alındığında gerekçe ve itiraz yolu kullanıcıya açık kalır. '
                    'Destek için $supportEmail adresine yazabilirsin.',
                    style: TextStyle(color: c.textMuted, height: 1.5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              children: <Widget>[
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.accentCoral.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.info_outline_rounded,
                        size: 36, color: c.accentCoral),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  text,
                  key: const Key('suspended-reason'),
                  style: TextStyle(
                    fontSize: 16,
                    color: c.textMuted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      ListTile(
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text('Kararı incele'),
                        subtitle: const Text('Kayıtlı telefon numaranı belirt'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _copySupportAddress(context),
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.chat_bubble_outline_rounded,
                            color: c.textMuted),
                        title: const Text('Destek'),
                        subtitle: Text(supportEmail),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _copySupportAddress(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: () => _copySupportAddress(context),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  child: const Text('İtiraz oluştur'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => ref
                      .read(authControllerProvider.notifier)
                      .clearSuspension(),
                  child: const Text('Ziyaretçi olarak devam et'),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 3,
        onSelect: (_) =>
            ref.read(authControllerProvider.notifier).clearSuspension(),
        onAction: () =>
            ref.read(authControllerProvider.notifier).clearSuspension(),
        actionTooltip: 'Oluştur',
      ),
    );
  }

  Future<void> _copySupportAddress(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: supportEmail));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Destek e-posta adresi kopyalandı: $supportEmail')));
  }
}
