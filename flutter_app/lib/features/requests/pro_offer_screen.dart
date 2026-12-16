import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../pro_onboarding/payout_profile.dart';
import '../pro_onboarding/payout_profile_screen.dart';
import 'lead_models.dart';
import 'lead_photo_strip.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';

/// Pro side of a lead: details, the pro's earlier offers, and the offer form.
class ProOfferScreen extends ConsumerStatefulWidget {
  const ProOfferScreen({super.key, required this.leadId, this.lead});
  final int leadId;
  final Lead? lead;

  @override
  ConsumerState<ProOfferScreen> createState() => _ProOfferScreenState();
}

class _ProOfferScreenState extends ConsumerState<ProOfferScreen> {
  final TextEditingController _price = TextEditingController();
  final TextEditingController _note = TextEditingController();
  String _duration = kOfferDurations[1];
  String _warranty = kOfferWarranties.first;
  Map<String, String> _errors = const <String, String>{};
  bool _sending = false;
  int _priceKurus = 0;

  /// Set when the server says the lead is closed (opened from an old
  /// notification): the form gives way to this notice.
  String? _closedNotice;

  @override
  void dispose() {
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  Lead? _lead() {
    final List<Lead>? list = ref.watch(proLeadsProvider).value;
    if (list == null) return widget.lead;
    for (final Lead l in list) {
      if (l.leadId == widget.leadId) return l;
    }
    return widget.lead;
  }

  OfferDraft _draft() => OfferDraft(
        leadId: widget.leadId,
        priceKurus: _priceKurus,
        estimatedDuration: _duration,
        warrantyLabel: _warranty,
        proposalNote: _note.text,
      );

  Future<void> _submit() async {
    final OfferDraft draft = _draft();
    final Map<String, String> errors = draft.validate();
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _sending = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(offersRepositoryProvider).submit(draft);
      ref.invalidate(myOffersProvider(widget.leadId));
      _price.clear();
      _note.clear();
      _priceKurus = 0;
      messenger.showSnackBar(
          const SnackBar(content: Text('Teklifiniz gönderildi.')));
    } on ApiException catch (e) {
      if (e.errorCode == kErrorPayoutProfileRequired) {
        // 409 from pro_offers.php: no READY/ACTIVE payout profile yet.
        if (mounted) await showPayoutRequiredSheet(context);
      } else if (const <String>{
        'LEAD_EXPIRED',
        'LEAD_CANCELLED',
        'LEAD_NOT_OPEN'
      }.contains(e.errorCode)) {
        if (mounted) setState(() => _closedNotice = e.message);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Lead? lead = _lead();
    final AsyncValue<List<Offer>> mine =
        ref.watch(myOffersProvider(widget.leadId));
    // Opened from a notification without the lead: the pro's own offers
    // carry the lead's state, else assume open until the server says no.
    final String? fromOffers = mine.value
        ?.map((Offer o) => o.leadState)
        .firstWhere((String? s) => s != null, orElse: () => null);
    // No lead in the list and no offer of ours on it: ask the server, so a
    // closed lead shows the notice instead of an empty form that ends in 409.
    final String? knownState = fromOffers ??
        (lead == null && mine.hasValue
            ? ref.watch(proLeadStateProvider(widget.leadId)).value
            : null);
    final bool open = _closedNotice == null &&
        (lead?.isOpen ??
            (knownState == null || knownState == 'OPEN_FOR_OFFERS'));
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: Text(lead?.serviceTitle ?? 'Talep #${widget.leadId}'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          if (lead != null) _LeadDetails(lead: lead),
          const SizedBox(height: 16),
          const Text('Tekliflerim',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          ...switch (mine) {
            AsyncValue<List<Offer>>(hasValue: true, :final value)
                when value != null =>
              value.isEmpty
                  ? <Widget>[
                      Text('Bu talebe henüz teklif vermediniz.',
                          style: TextStyle(color: context.colors.textMuted))
                    ]
                  : <Widget>[
                      for (final Offer o in value)
                        _MyOfferTile(
                            offer: o,
                            onWithdraw: o.isPending
                                ? () => _withdraw(context, ref, o)
                                : null),
                    ],
            AsyncValue<List<Offer>>(hasError: true, :final error) => <Widget>[
                Text(userMessage(error),
                    style: TextStyle(color: context.colors.textMuted))
              ],
            _ => const <Widget>[ShimmerBox(height: 64)],
          },
          const SizedBox(height: 20),
          if (!open)
            _Banner(
                text: _closedNotice ??
                    'Bu talep yeni tekliflere kapalı (${lead?.stateLabel ?? 'kapalı'}).')
          else
            _OfferForm(
              price: _price,
              note: _note,
              duration: _duration,
              warranty: _warranty,
              errors: _errors,
              sending: _sending,
              priceKurus: _priceKurus,
              onPrice: (String v) {
                final double? tl = double.tryParse(v.replaceAll(',', '.'));
                setState(() => _priceKurus = ((tl ?? 0) * 100).round());
              },
              onDuration: (String v) => setState(() => _duration = v),
              onWarranty: (String v) => setState(() => _warranty = v),
              onSubmit: _submit,
            ),
        ],
      ),
    );
  }
}

class _LeadDetails extends StatelessWidget {
  const _LeadDetails({required this.lead});
  final Lead lead;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(lead.summary,
                  style:
                      TextStyle(color: context.colors.amberText, fontSize: 12)),
              const SizedBox(height: 6),
              Text(lead.details.isEmpty ? 'Ayrıntı yok.' : lead.details),
              if (lead.photos.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                LeadPhotoStrip(photos: lead.photos),
              ],
              if (lead.contactPhone.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text('İletişim: ${lead.contactPhone}',
                    style: TextStyle(color: context.colors.textMuted)),
              ],
              const SizedBox(height: 8),
              Text(lead.stateLabel,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.colors.accentSecondary)),
            ]),
      ),
    );
  }
}

/// Takes a pending offer back after a confirmation.
Future<void> _withdraw(BuildContext context, WidgetRef ref, Offer o) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('Teklifi geri çek'),
      content: Text(
          '${UstanomiDomain.formatMoneyFromKurus(o.priceKurus)} tutarındaki teklifin kapanacak; istersen yeni teklif verebilirsin.'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Vazgeç')),
        FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: context.colors.accentCoral),
            child: const Text('Geri çek')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(offersRepositoryProvider).withdraw(o.offerId);
    ref.invalidate(myOffersProvider(o.leadId));
    ref.invalidate(myAllOffersProvider);
    messenger
        .showSnackBar(const SnackBar(content: Text('Teklif geri çekildi.')));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _MyOfferTile extends StatelessWidget {
  const _MyOfferTile({required this.offer, this.onWithdraw});
  final Offer offer;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(UstanomiDomain.formatMoneyFromKurus(offer.priceKurus),
          style: UstanomiTokens.tabularMono),
      subtitle: Text('${offer.estimatedDuration} · ${offer.warrantyLabel}\n'
          '${offer.proposalNote}'),
      isThreeLine: true,
      // Tight: the tile gives its trailing slot 56 px.
      trailing: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Text(offer.stateLabel,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: offer.isAccepted
                        ? context.colors.accentSecondary
                        : context.colors.textMuted)),
            if (onWithdraw != null)
              TextButton(
                  onPressed: onWithdraw,
                  style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: context.colors.accentCoral),
                  child: const Text('Geri çek')),
          ]),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.bgElevated,
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
      ),
      child: Text(text, style: TextStyle(color: context.colors.textMuted)),
    );
  }
}

class _OfferForm extends StatelessWidget {
  const _OfferForm({
    required this.price,
    required this.note,
    required this.duration,
    required this.warranty,
    required this.errors,
    required this.sending,
    required this.priceKurus,
    required this.onPrice,
    required this.onDuration,
    required this.onWarranty,
    required this.onSubmit,
  });

  final TextEditingController price;
  final TextEditingController note;
  final String duration;
  final String warranty;
  final Map<String, String> errors;
  final bool sending;
  final int priceKurus;
  final ValueChanged<String> onPrice;
  final ValueChanged<String> onDuration;
  final ValueChanged<String> onWarranty;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final EscrowSplitResult? split = priceKurus > 0
        ? UstanomiDomain.calculateEscrowSplitKurus(priceKurus)
        : null;
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text('Teklif ver',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          TextField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: onPrice,
            decoration: InputDecoration(
                labelText: 'Fiyat (TL)',
                hintText: '1500',
                errorText: errors['price']),
          ),
          if (split != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  'Emanet (escrow): size geçecek '
                  '${UstanomiDomain.formatMoneyFromKurus(split.proPayoutKurus)}, '
                  'platform payı '
                  '${UstanomiDomain.formatMoneyFromKurus(split.platformFeeKurus)}',
                  style:
                      TextStyle(color: context.colors.textMuted, fontSize: 12)),
            ),
          const SizedBox(height: 12),
          DropdownMenu<String>(
            initialSelection: duration,
            label: const Text('Süre'),
            expandedInsets: EdgeInsets.zero,
            onSelected: (String? v) => v == null ? null : onDuration(v),
            dropdownMenuEntries: <DropdownMenuEntry<String>>[
              for (final String d in kOfferDurations)
                DropdownMenuEntry<String>(value: d, label: d),
            ],
          ),
          const SizedBox(height: 12),
          DropdownMenu<String>(
            initialSelection: warranty,
            label: const Text('Ek garanti'),
            errorText: errors['warranty'],
            expandedInsets: EdgeInsets.zero,
            onSelected: (String? v) => v == null ? null : onWarranty(v),
            dropdownMenuEntries: <DropdownMenuEntry<String>>[
              for (final String w in kOfferWarranties)
                DropdownMenuEntry<String>(value: w, label: w),
            ],
          ),
          const SizedBox(height: 12),
          Text(warrantyDetails(warranty),
              style: TextStyle(color: context.colors.textMuted, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            minLines: 3,
            maxLines: 6,
            maxLength: OfferDraft.maxNote,
            decoration: InputDecoration(
                labelText: 'Teklif açıklaması',
                hintText: 'Malzeme, keşif, ödeme koşulları…',
                errorText: errors['note']),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: sending ? null : onSubmit,
            icon: sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: const Text('Teklif gönder'),
          ),
        ]);
  }
}
