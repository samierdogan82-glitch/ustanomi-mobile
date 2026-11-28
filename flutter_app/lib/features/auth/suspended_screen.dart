import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../legal/legal_texts.dart';
import 'auth_controller.dart';

/// Full-screen notice shown (via router redirect) once the server answers
/// `ACCOUNT_SUSPENDED`. The user is already signed out; the only ways on are
/// writing to support or continuing as a visitor.
class SuspendedScreen extends ConsumerWidget {
  const SuspendedScreen({super.key, this.reason});

  /// Overrides the reason kept in [AuthState] (tests, deep links).
  final String? reason;

  static const String title = 'Hesabınız askıya alındı';

  /// [kLegalEmail] is still a bracketed placeholder; strip the brackets so the
  /// copied text is a usable address. Replace with a mail launcher once
  /// url_launcher is on the radar.
  static final String supportEmail =
      kLegalEmail.replaceAll('[', '').replaceAll(']', '');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String text = reason ??
        ref.watch(authControllerProvider
            .select((AuthState s) => s.suspendedReason)) ??
        'Hesabınız askıya alındı.';
    return Scaffold(
      backgroundColor: UstanomiTokens.bgPrimary,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(UstanomiTokens.space6),
              children: <Widget>[
                Container(
                  width: 88,
                  height: 88,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: UstanomiTokens.accentCoral.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.block,
                      size: 44, color: UstanomiTokens.accentCoral),
                ),
                const SizedBox(height: UstanomiTokens.space6),
                const Text(title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: UstanomiTokens.textPrimary)),
                const SizedBox(height: UstanomiTokens.space3),
                Text(text,
                    key: const Key('suspended-reason'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: UstanomiTokens.textMuted, height: 1.5)),
                const SizedBox(height: UstanomiTokens.space4),
                const Text(
                  'Bir hata olduğunu düşünüyorsanız destek ekibine yazın; '
                  'kayıtlı telefon numaranızı belirtin.',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: UstanomiTokens.textMuted, height: 1.5),
                ),
                const SizedBox(height: UstanomiTokens.space8),
                FilledButton.icon(
                  onPressed: () => _copySupportAddress(context),
                  icon: const Icon(Icons.mail_outline),
                  label: const Text('Destek'),
                ),
                const SizedBox(height: UstanomiTokens.space2),
                Text(supportEmail,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 12)),
                const SizedBox(height: UstanomiTokens.space4),
                TextButton(
                  // Clearing the flag is enough: the router's redirect sends
                  // the cleared account from /suspended back to the feed.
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
    );
  }

  /// No mail launcher dependency yet: the address goes to the clipboard so the
  /// user can paste it into any mail app.
  Future<void> _copySupportAddress(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: supportEmail));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Destek e-posta adresi kopyalandı: $supportEmail')));
  }
}
