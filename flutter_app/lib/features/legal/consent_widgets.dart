import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';

/// Text of the sign-in checkbox; the two document names are links.
const String kConsentStatement =
    '18 yaşından büyüğüm; Kullanım Koşulları ve KVKK Aydınlatma Metni\'ni okudum, kabul ediyorum';

/// "18 yaşından büyüğüm; Kullanım Koşulları ve KVKK Aydınlatma Metni'ni
/// okudum, kabul ediyorum" with the document names linking to /legal/...
///
/// Used next to the checkbox on the OTP code step and in the re-consent sheet.
class ConsentStatement extends StatelessWidget {
  const ConsentStatement({super.key, this.fontSize = 13});
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final TextStyle base = TextStyle(fontSize: fontSize, height: 1.4);
    final TextStyle link = TextStyle(
        color: context.colors.amberText,
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        decoration: TextDecoration.underline,
        decorationColor: context.colors.amberText);
    Widget doc(String slug, String label) => Semantics(
          link: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => context.push('/legal/$slug'),
            child: Text(label, style: link),
          ),
        );
    return Semantics(
      label: kConsentStatement,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: <Widget>[
          Text('18 yaşından büyüğüm;', style: base),
          doc('kullanim-kosullari', 'Kullanım Koşulları'),
          Text('ve', style: base),
          doc('kvkk', 'KVKK Aydınlatma Metni\'ni'),
          Text('okudum, kabul ediyorum', style: base),
        ],
      ),
    );
  }
}

/// Checkbox + [ConsentStatement] row; tapping the text (outside the links)
/// toggles the box too.
class ConsentCheckbox extends StatelessWidget {
  const ConsentCheckbox(
      {super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Checkbox(
          key: const Key('consent-checkbox'),
          value: value,
          onChanged: (bool? v) => onChanged(v ?? false),
          activeColor: context.colors.accentAmber,
          checkColor: context.colors.onAccent,
          semanticLabel: kConsentStatement,
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => onChanged(!value),
            child: const Padding(
              padding: EdgeInsets.only(top: 12),
              child: ConsentStatement(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the non-dismissible re-consent sheet on the root navigator: the
/// legal texts changed since this account accepted them (`needsConsent`).
/// Resolves when the user accepted (true) or signed out (false).
Future<bool> showReconsentSheet(BuildContext rootContext) async {
  final bool? ok = await showModalBottomSheet<bool>(
    context: rootContext,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: rootContext.colors.bgSurface,
    builder: (_) => const ReconsentSheet(),
  );
  return ok ?? false;
}

/// Body of [showReconsentSheet]; a widget so tests can pump it directly.
class ReconsentSheet extends ConsumerStatefulWidget {
  const ReconsentSheet({super.key, this.appOutdated});

  /// Test override; by default read from the signed-in user
  /// ([AuthUser.appOutdatedForLegal]).
  final bool? appOutdated;

  @override
  ConsumerState<ReconsentSheet> createState() => _ReconsentSheetState();
}

class _ReconsentSheetState extends ConsumerState<ReconsentSheet> {
  bool _accepted = false;
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    if (_busy || !_accepted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).acceptTerms();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Onay kaydedilemedi. Lütfen tekrar deneyin.';
        });
      }
    }
  }

  Future<void> _signOut() async {
    await ref.read(authControllerProvider.notifier).logout();
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    // The server publishes a newer version than this build carries: the
    // embedded texts are old, so accepting is not offered — updating is.
    final bool outdated = widget.appOutdated ??
        ref.watch(authControllerProvider
            .select((AuthState s) => s.user?.appOutdatedForLegal ?? false));
    return PopScope(
      canPop: false,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(outdated ? 'Uygulamayı güncelleyin' : 'Koşullar güncellendi',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                outdated
                    ? 'Yasal metinler bu sürümden sonra güncellendi. Devam etmek için Ustanomi\'nin yeni sürümünü mağazadan yükleyin.'
                    : 'Kullanım Koşulları ve KVKK Aydınlatma Metni yenilendi. Ustanomi\'yi kullanmaya devam etmek için güncel metinleri kabul etmeniz gerekir.',
                style: TextStyle(color: context.colors.textMuted, height: 1.4),
              ),
              const SizedBox(height: 12),
              if (!outdated)
                ConsentCheckbox(
                  value: _accepted,
                  onChanged: (bool v) => setState(() => _accepted = v),
                ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(_error!,
                      style: TextStyle(color: context.colors.accentCoral)),
                ),
              ],
              const SizedBox(height: 16),
              if (!outdated)
                FilledButton(
                  onPressed: _accepted && !_busy ? _accept : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: context.colors.accentAmber,
                    foregroundColor: context.colors.onAccent,
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  child: _busy
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.5, color: context.colors.onAccent))
                      : const Text('Kabul ediyorum'),
                ),
              TextButton(
                onPressed: _busy ? null : _signOut,
                child: const Text('Kabul etmiyorum, çıkış yap'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
