import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'payout_profile.dart';

/// Route of the payout form (root navigator).
const String kPayoutProfilePathRoute = '/profile/payout';

/// `/profile/payout`: legal name, TCKN/VKN and IBAN. Shows the masked IBAN
/// once saved; the raw IBAN never comes back from the server.
class PayoutProfileScreen extends ConsumerStatefulWidget {
  const PayoutProfileScreen({super.key, this.onSaved});

  /// Called after a successful save (the router pops by default).
  final VoidCallback? onSaved;

  @override
  ConsumerState<PayoutProfileScreen> createState() =>
      _PayoutProfileScreenState();
}

class _PayoutProfileScreenState extends ConsumerState<PayoutProfileScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _taxId = TextEditingController();
  final TextEditingController _iban = TextEditingController();
  Map<String, String> _errors = const <String, String>{};
  bool _saving = false;
  bool _seeded = false;

  @override
  void dispose() {
    _name.dispose();
    _taxId.dispose();
    _iban.dispose();
    super.dispose();
  }

  void _seed(PayoutProfile? p) {
    if (_seeded || p == null) return;
    _seeded = true;
    _name.text = p.legalName;
  }

  PayoutProfileDraft _draft() => PayoutProfileDraft(
      legalName: _name.text, taxId: _taxId.text, iban: _iban.text);

  Future<void> _save() async {
    final PayoutProfileDraft draft = _draft();
    final Map<String, String> errors = draft.validate();
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(payoutProfileRepositoryProvider).save(draft);
      ref.invalidate(payoutProfileProvider);
      _taxId.clear();
      _iban.clear();
      messenger.showSnackBar(
          const SnackBar(content: Text('Ödeme bilgileri kaydedildi.')));
      if (!mounted) return;
      final VoidCallback? onSaved = widget.onSaved;
      if (onSaved != null) {
        onSaved();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<PayoutProfile?> profile = ref.watch(payoutProfileProvider);
    _seed(profile.value);
    final PayoutProfile? saved = profile.value;
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('Ödeme bilgileri'),
        backgroundColor: UstanomiTokens.bgPrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          if (profile.isLoading)
            const ShimmerBox(height: 72)
          else if (saved != null)
            _SavedCard(profile: saved)
          else
            const _Banner(
                text:
                    'Güvenli havuzdan size aktarılacak ödemeler için IBAN, ad soyad '
                    'veya unvan ve T.C. Kimlik No ya da Vergi No gerekir. Bilgiler '
                    'şifreli saklanır; teklif vermek için zorunludur.'),
          const SizedBox(height: 16),
          Text(saved == null ? 'Bilgileri gir' : 'Bilgileri güncelle',
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: PayoutProfileDraft.maxName,
            decoration: InputDecoration(
                labelText: 'Ad soyad / unvan',
                hintText: 'IBAN sahibinin adı veya şirket unvanı',
                counterText: '',
                errorText: _errors['legalName']),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _taxId,
            keyboardType: TextInputType.number,
            maxLength: 11,
            decoration: InputDecoration(
                labelText: 'T.C. Kimlik No veya Vergi No',
                hintText: '11 ya da 10 hane',
                counterText: '',
                errorText: _errors['taxId']),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _iban,
            keyboardType: TextInputType.text,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: InputDecoration(
                labelText: 'IBAN',
                hintText: 'TR00 0000 0000 0000 0000 0000 00',
                errorText: _errors['iban']),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.lock_outline),
            label: const Text('Kaydet'),
          ),
          const SizedBox(height: 8),
          const Text(
              'IBAN AES-256 ile şifrelenir, yalnızca son 4 hanesi görünür. '
              'Kimlik/vergi numarası özet (hash) olarak saklanır.',
              style: TextStyle(color: UstanomiTokens.textMuted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _SavedCard extends StatelessWidget {
  const _SavedCard({required this.profile});
  final PayoutProfile profile;

  @override
  Widget build(BuildContext context) {
    final Color color = profile.isReady
        ? UstanomiTokens.accentSecondary
        : UstanomiTokens.accentAmber;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: UstanomiTokens.bgElevated,
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              Icon(Icons.account_balance_outlined, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(profile.legalName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700))),
              PayoutStatusBadge(status: profile.status),
            ]),
            const SizedBox(height: 8),
            Text(profile.ibanMasked, style: UstanomiTokens.tabularMono),
          ]),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: UstanomiTokens.bgElevated,
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        ),
        child:
            Text(text, style: const TextStyle(color: UstanomiTokens.textMuted)),
      );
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
        ? UstanomiTokens.accentSecondary
        : s == PayoutStatus.rejected
            ? UstanomiTokens.accentCoral
            : UstanomiTokens.accentAmber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999)),
      child: Text(PayoutStatus.label(s),
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700)),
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
    backgroundColor: UstanomiTokens.bgSurface,
    builder: (BuildContext ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Row(children: <Widget>[
              Icon(Icons.account_balance_outlined,
                  color: UstanomiTokens.accentAmber),
              SizedBox(width: 10),
              Expanded(
                child: Text('Önce ödeme bilgilerini gir',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 8),
            const Text(
                'Güvenli havuzdaki ödemenin sana aktarılabilmesi için IBAN, ad soyad '
                'veya unvan ve T.C. Kimlik No ya da Vergi No gerekir. Bir kez girince '
                'tüm taleplere teklif verebilirsin.',
                style: TextStyle(color: UstanomiTokens.textMuted)),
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
