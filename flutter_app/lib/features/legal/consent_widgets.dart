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

/// UST-150 Ekran 004 — Üyelik koşulları alt penceresi (kampanya tercihi
/// üyelikten bağımsızdır).
Future<bool> showMembershipConsentSheet(BuildContext rootContext) async {
  final bool? ok = await showModalBottomSheet<bool>(
    context: rootContext,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: rootContext.colors.bgSurface,
    builder: (_) => const MembershipConsentSheet(),
  );
  return ok ?? false;
}

class MembershipConsentSheet extends StatefulWidget {
  const MembershipConsentSheet({super.key});

  @override
  State<MembershipConsentSheet> createState() => _MembershipConsentSheetState();
}

class _MembershipConsentSheetState extends State<MembershipConsentSheet> {
  bool _accepted = false;
  bool _marketing = false;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Üyelik koşulları',
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('İşlemden önce belgeleri incele.',
                style: TextStyle(color: c.textMuted)),
            const SizedBox(height: 16),
            Material(
              color: c.bgPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: c.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  ListTile(
                    leading:
                        Icon(Icons.description_outlined, color: c.amberText),
                    title: const Text('Üyelik sözleşmesi'),
                    subtitle: const Text('Metni aç'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/legal/kullanim-kosullari'),
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  ListTile(
                    leading:
                        Icon(Icons.description_outlined, color: c.amberText),
                    title: const Text('Kişisel veri aydınlatması'),
                    subtitle: const Text('Metni aç'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/legal/kvkk'),
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  CheckboxListTile(
                    key: const Key('membership-terms-checkbox'),
                    value: _accepted,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: c.accentSecondary,
                    title: const Text('Üyelik sözleşmesini kabul ediyorum'),
                    onChanged: (bool? v) =>
                        setState(() => _accepted = v ?? false),
                  ),
                  Divider(height: 1, color: c.borderSubtle),
                  SwitchListTile(
                    key: const Key('membership-marketing-switch'),
                    value: _marketing,
                    title: const Text('Kampanyaları almak istiyorum'),
                    onChanged: (bool v) => setState(() => _marketing = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              key: const Key('membership-complete-cta'),
              onPressed:
                  _accepted ? () => Navigator.of(context).pop(true) : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              child: const Text('Üyeliği tamamla'),
            ),
          ],
        ),
      ),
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
    showDragHandle: true,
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
                      fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                outdated
                    ? 'Yasal metinler bu sürümden sonra güncellendi. Devam etmek için Ustanomi\'nin yeni sürümünü mağazadan yükleyin.'
                    : 'Hizmet koşullarının yeni sürümünü incele. Kullanım Koşulları ve KVKK Aydınlatma Metni yenilendi.',
                style: TextStyle(color: context.colors.textMuted, height: 1.4),
              ),
              const SizedBox(height: 12),
              if (!outdated) ...<Widget>[
                Material(
                  color: context.colors.bgPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: context.colors.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: Icon(Icons.description_outlined,
                        color: context.colors.amberText),
                    title: const Text('Değişen bölümler'),
                    subtitle: const Text('Ödeme ve iptal kuralları'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/legal/kullanim-kosullari'),
                  ),
                ),
                const SizedBox(height: 8),
                ConsentCheckbox(
                  value: _accepted,
                  onChanged: (bool v) => setState(() => _accepted = v),
                ),
              ],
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
