import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import 'payout_info.dart';
import 'payout_profile.dart';

const String kPayoutProfilePathRoute = '/profile/payout';

int? _owner(AuthState auth, PayoutProfileRepository repo) {
  if (auth.restoring || auth.isSuspended || auth.needsConsent) return null;
  if (!auth.isLoggedIn &&
      auth.user == null &&
      repo is DemoPayoutProfileRepository) {
    return 0;
  }
  return auth.isLoggedIn && auth.isPro && (auth.user?.id ?? 0) > 0
      ? auth.user!.id
      : null;
}

class PayoutProfileScreen extends ConsumerWidget {
  const PayoutProfileScreen({super.key, this.onSaved});
  final VoidCallback? onSaved;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final repo = ref.watch(payoutProfileRepositoryProvider);
    final id = _owner(auth, repo);
    if (id == null) {
      return Scaffold(
          appBar: AppBar(
              leading: backOrHome(context),
              title: const Text('Ödeme bilgileri')),
          body: Center(
              child: auth.restoring
                  ? const CircularProgressIndicator()
                  : const Text(
                      'Ödeme bilgileri için usta hesabınla giriş yap.')));
    }
    return _PayoutForm(key: ValueKey(id), owner: id, onSaved: onSaved);
  }
}

class _PayoutForm extends ConsumerStatefulWidget {
  const _PayoutForm({super.key, required this.owner, this.onSaved});
  final int owner;
  final VoidCallback? onSaved;
  @override
  ConsumerState<_PayoutForm> createState() => _PayoutFormState();
}

class _PayoutFormState extends ConsumerState<_PayoutForm> {
  final _name = TextEditingController();
  final _taxId = TextEditingController();
  final _iban = TextEditingController();
  Map<String, String> _errors = {};
  bool _saving = false;
  bool _seeded = false;
  String? problem;

  @override
  void dispose() {
    _name.dispose();
    _taxId.dispose();
    _iban.dispose();
    super.dispose();
  }

  bool get current =>
      mounted &&
      _owner(ref.read(authControllerProvider),
              ref.read(payoutProfileRepositoryProvider)) ==
          widget.owner;

  Future<void> _save() async {
    if (!current || _saving) return;
    FocusScope.of(context).unfocus();
    final draft = PayoutProfileDraft(
        legalName: _name.text, taxId: _taxId.text, iban: _iban.text);
    setState(() {
      _errors = draft.validate();
      problem = null;
    });
    if (_errors.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(payoutProfileRepositoryProvider).save(draft);
      if (!mounted || !current) return;
      _taxId.clear();
      _iban.clear();
      ref.invalidate(payoutProfileProvider);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ödeme bilgileri kaydedildi.')));
      if (widget.onSaved != null) {
        widget.onSaved!();
      } else if (ModalRoute.of(context)?.isCurrent == true &&
          Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted || !current) return;
      setState(() => problem = switch (e) {
            ApiException(errorCode: 'PAYOUT_CHANGE_LOCKED') =>
              'Ödeme aktarımı sürerken bilgilerini değiştiremezsin.',
            ApiException(errorCode: 'TAX_ID_MISMATCH') =>
              'Kimlik bilgini doğrulamada kullandığın numarayla karşılaştır.',
            ApiException(statusCode: 429) =>
              'Çok fazla deneme yaptın. Daha sonra tekrar dene.',
            ApiException(statusCode: 401 || 403) =>
              'Oturumunu ve usta yetkini kontrol et.',
            _ => 'Kayıt doğrulanamadı. Bilgilerini kontrol edip tekrar dene.',
          });
    } finally {
      if (current) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(payoutProfileProvider);
    final saved = profile.value;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? context.colors.bgElevated : Colors.white;
    final line = dark ? Colors.white24 : const Color(0xffe8dcd0);
    if (!_seeded && saved != null && !profile.isLoading && !profile.hasError) {
      _seeded = true;
      _name.text = saved.legalName;
    }
    void info() {
      FocusScope.of(context).unfocus();
      showPayoutInfo(context);
    }

    Widget field(
        TextEditingController ctrl, String name, String label, IconData icon,
        {String? hint}) {
      final private = ctrl != _name;
      final outline = OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: line));
      return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: ctrl,
            enabled: !_saving,
            obscureText: private,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType:
                ctrl == _taxId ? TextInputType.number : TextInputType.text,
            textCapitalization: ctrl == _iban
                ? TextCapitalization.characters
                : TextCapitalization.words,
            textInputAction:
                ctrl == _taxId ? TextInputAction.done : TextInputAction.next,
            maxLength: ctrl == _name ? PayoutProfileDraft.maxName : null,
            decoration: InputDecoration(
                filled: true,
                fillColor: base,
                border: outline,
                enabledBorder: outline,
                prefixIcon: Icon(icon),
                labelText: label,
                hintText: hint,
                counterText: '',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                errorMaxLines: 6,
                errorText: _errors[name],
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 22, horizontal: 12)),
          ));
    }

    return Scaffold(
      backgroundColor: dark ? null : const Color(0xfffcf9f5),
      appBar: AppBar(
          leading: backOrHome(context),
          title: const Text('Ödeme bilgileri',
              style: TextStyle(fontWeight: FontWeight.w800)),
          backgroundColor: dark ? null : const Color(0xfffcf9f5),
          actions: [
            IconButton(
                tooltip: 'Ödeme hesabı',
                onPressed: _saving ? null : info,
                icon: const Icon(Icons.info_outline))
          ]),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: profile.isLoading
            ? const ShimmerBox(height: 72)
            : profile.hasError
                ? SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Ödeme bilgileri yüklenemedi.'),
                    TextButton(
                        onPressed: () => ref.invalidate(payoutProfileProvider),
                        child: const Text('Tekrar dene')),
                  ]))
                : CustomScrollView(slivers: [
                    SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                        sliver: SliverList.list(children: [
                          const Text(
                              'Bilgiler herkese açık profilinde görünmez.',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 16),
                          if (saved != null) ...[
                            Text(saved.ibanMasked,
                                style: UstanomiTokens.tabularMono),
                            Align(
                                alignment: Alignment.centerLeft,
                                child: PayoutStatusBadge(status: saved.status)),
                            const SizedBox(height: 8),
                          ],
                          Text(saved == null
                              ? 'Bilgileri gir'
                              : 'Bilgileri güncelle'),
                          const SizedBox(height: 16),
                          field(_name, 'legalName', 'Ad soyad / unvan',
                              Icons.person_outline,
                              hint: 'Hesap sahibi'),
                          field(_iban, 'iban', 'IBAN', Icons.credit_card,
                              hint: 'TR ile başlayan 26 karakter'),
                          field(_taxId, 'taxId', 'T.C. Kimlik No veya Vergi No',
                              Icons.lock_outline,
                              hint: '11 ya da 10 hane'),
                          Material(
                              color: base,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(color: line)),
                              child: ListTile(
                                  leading: const Icon(Icons.info_outline),
                                  trailing: const Icon(Icons.chevron_right),
                                  title: const Text(
                                      'Bu bilgilere neden ihtiyaç var?'),
                                  onTap: _saving ? null : info)),
                          if (problem != null)
                            Semantics(
                                liveRegion: true,
                                child: Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text(problem!))),
                        ])),
                    SliverFillRemaining(
                        hasScrollBody: false,
                        child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xfffaa925),
                                      foregroundColor: const Color(0xff211b15),
                                      minimumSize:
                                          const Size(double.infinity, 50)),
                                  onPressed: _saving ? null : _save,
                                  child: _saving
                                      ? const CircularProgressIndicator(
                                          semanticsLabel: 'Kaydediliyor')
                                      : const Text('Kaydet',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 16)),
                                )))),
                  ]),
      ))),
    );
  }
}

/// Pill: Hazır / Eksik / Onay bekliyor / Reddedildi.
class PayoutStatusBadge extends StatelessWidget {
  const PayoutStatusBadge({super.key, required this.status});

  /// `PayoutStatus` value, or null when no profile exists.
  final String? status;

  @override
  Widget build(BuildContext context) {
    final String s = status ?? PayoutStatus.draft;
    final Color color = PayoutStatus.isReady(s)
        ? context.colors.accentSecondary
        : s == PayoutStatus.rejected
            ? context.colors.accentCoral
            : context.colors.amberText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999)),
      child: Text(PayoutStatus.label(s),
          style: TextStyle(
              color: Theme.of(context).brightness == Brightness.dark
                  ? color
                  : PayoutStatus.isReady(s)
                      ? const Color(0xff00523a)
                      : s == PayoutStatus.rejected
                          ? const Color(0xff852525)
                          : const Color(0xff743900),
              fontSize: 12,
              fontWeight: FontWeight.w700)),
    );
  }
}

/// Profile screen row for pros: masked IBAN (or a hint) + READY/missing badge,
/// opens `/profile/payout`.
class PayoutProfileTile extends ConsumerWidget {
  const PayoutProfileTile({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<PayoutProfile?> profile = ref.watch(payoutProfileProvider);
    final PayoutProfile? p = profile.value;
    return ListTile(
      leading: const Icon(Icons.account_balance_outlined),
      title: const Text('Ödeme bilgileri'),
      subtitle: Text(switch (profile) {
        AsyncValue<PayoutProfile?>(isLoading: true) => 'Yükleniyor…',
        AsyncValue<PayoutProfile?>(hasError: true) =>
          'Yüklenemedi, dokunup tekrar deneyin.',
        _ => p == null
            ? 'IBAN ve kimlik/vergi numaranı gir; teklif için gerekli.'
            : '${p.ibanMasked} · ${p.legalName}',
      }),
      trailing: profile.isLoading ? null : PayoutStatusBadge(status: p?.status),
      onTap: onOpen,
    );
  }
}

/// `pro_offers.php` 409 PAYOUT_PROFILE_REQUIRED: explain and offer the form.
/// Root navigator so the floating nav never covers it. [onOpenPayout]
/// defaults to pushing `/profile/payout`.
Future<void> showPayoutRequiredSheet(BuildContext context,
    {VoidCallback? onOpenPayout}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    builder: (BuildContext ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(children: <Widget>[
              Icon(Icons.account_balance_outlined,
                  color: context.colors.amberText),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Önce ödeme bilgilerini gir',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
                'PayTR\'den ödeme alabilmen için IBAN, ad soyad '
                'veya unvan ve T.C. Kimlik No ya da Vergi No gerekir. Ödeme hesabının '
                'uygunluğu ayrıca kontrol edilir.',
                style: TextStyle(color: context.colors.textMuted)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                if (onOpenPayout != null) {
                  onOpenPayout();
                } else {
                  context.push(kPayoutProfilePathRoute);
                }
              },
              icon: const Icon(Icons.arrow_forward),
              label: const Text('Ödeme bilgilerini gir'),
            ),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Sonra')),
          ]),
    ),
  );
}
