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
import 'quote_panel.dart';
import '../messages/messages_models.dart';
import '../messages/messages_repository.dart';

/// Pro side of a lead: details, the pro's earlier offers, and the offer form.
class ProOfferScreen extends ConsumerStatefulWidget {
  const ProOfferScreen({super.key, required this.leadId, this.lead});
  final int leadId;
  final Lead? lead;

  @override
  ConsumerState<ProOfferScreen> createState() => _ProOfferScreenState();
}

class _ProOfferScreenState extends ConsumerState<ProOfferScreen> {
  final List<TextEditingController> _prices =
      List<TextEditingController>.generate(
          4, (i) => TextEditingController(text: i == 0 ? '' : '0'));
  final TextEditingController _hours = TextEditingController(text: '24');
  final TextEditingController _exclusions = TextEditingController(text: 'Yok');
  String _kind = 'FINAL';
  Offer? _editing;
  ChatMessage? _source;

  void _edit(Offer? offer) {
    final OfferQuote? q = offer?.quote;
    final amounts = <int>[
      q?.laborKurus ?? 0,
      q?.materialKurus ?? 0,
      q?.travelKurus ?? 0,
      q?.taxKurus ?? 0
    ];
    for (int i = 0; i < _prices.length; i++) {
      final int k = amounts[i];
      _prices[i].text = i == 0 && q == null
          ? ''
          : '${k ~/ 100},${(k % 100).toString().padLeft(2, '0')}';
    }
    _hours.text = '24';
    _exclusions.text = q?.exclusions ?? 'Yok';
    _note.clear();
    setState(() {
      _kind = 'FINAL';
      _editing = offer;
      _source = null;
      _errors = const <String, String>{};
    });
  }

  Future<void> _chooseMessage() async {
    final Offer? offer = _editing;
    if (offer == null) return;
    try {
      final MessagesRepository repo = ref.read(messagesRepositoryProvider);
      // Only accepted conversations. The API verifies the message belongs
      // to both parties of this offer before accepting the revision.
      final threads =
          (await repo.inbox()).threads.where((t) => !t.isRequest).toList();
      if (!mounted || _editing != offer) return;
      if (threads.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Seçilebilir bir sohbet yok.')));
        return;
      }
      final thread = await showModalBottomSheet<ChatThread>(
        context: context,
        builder: (ctx) => ListView(children: [
          const ListTile(title: Text('Bu işe ait müşteri sohbetini seçin')),
          for (final t in threads)
            ListTile(
                title: Text(t.other.name), onTap: () => Navigator.pop(ctx, t)),
        ]),
      );
      if (thread == null || !mounted || _editing != offer) return;
      final List<ChatMessage> messages = (await repo.thread(thread.threadCode))
          .messages
          .reversed
          .where((m) => !m.pending && !m.isPhoto && m.body.isNotEmpty)
          .toList();
      if (!mounted || _editing != offer) return;
      if (messages.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Bu müşteriyle seçilebilir mesaj yok.')));
        return;
      }
      final ChatMessage? selected = await showModalBottomSheet<ChatMessage>(
          context: context,
          builder: (ctx) => ListView(children: <Widget>[
                const ListTile(
                    title: Text('Değişikliğe kaynak olan mesajı seçin')),
                for (final m in messages)
                  ListTile(
                      title: Text(m.body), onTap: () => Navigator.pop(ctx, m)),
              ]));
      if (mounted && _editing == offer && selected != null) {
        setState(() => _source = selected);
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  final TextEditingController _note = TextEditingController();
  String _duration = kOfferDurations[1];
  String _warranty = kOfferWarranties.first;
  Map<String, String> _errors = const <String, String>{};
  bool _sending = false;
  int _amount(int i) => parseOfferMoney(_prices[i].text) ?? 0;
  int get _priceKurus => _amount(0) + _amount(1) + _amount(2) + _amount(3);

  /// Set when the server says the lead is closed (opened from an old
  /// notification): the form gives way to this notice.
  String? _closedNotice;

  @override
  void dispose() {
    for (final c in _prices) {
      c.dispose();
    }
    _hours.dispose();
    _exclusions.dispose();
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
        materialKurus: _amount(1),
        travelKurus: _amount(2),
        taxKurus: _amount(3),
        kind: _kind,
        exclusions: _exclusions.text,
        validHours: int.tryParse(_hours.text) ?? 0,
        estimatedDuration: _editing?.estimatedDuration ?? _duration,
        warrantyLabel: _editing?.warrantyLabel ?? _warranty,
        proposalNote: _note.text,
      );

  Future<void> _submit() async {
    final OfferDraft draft = _draft();
    final Map<String, String> errors = draft.validate();
    for (int i = 0; i < _prices.length; i++) {
      if (parseOfferMoney(_prices[i].text) == null) {
        errors['part$i'] = 'Geçerli bir fiyat girin.';
        errors.remove('price');
      }
    }
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _sending = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final OffersRepository repo = ref.read(offersRepositoryProvider);
      final Offer? editing = _editing;
      if (editing == null) {
        await repo.submit(draft);
      } else {
        await repo.propose(editing, draft, messageId: _source?.id);
      }
      if (!mounted) return;
      ref.invalidate(myOffersProvider(widget.leadId));
      ref.invalidate(myAllOffersProvider);
      ref.invalidate(offersProvider(widget.leadId));
      _edit(null);
      messenger.showSnackBar(SnackBar(
          content: Text(editing == null
              ? 'Teklifiniz gönderildi.'
              : 'Yeni fiyat müşteri onayına gönderildi.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 409) {
        ref.invalidate(myOffersProvider(widget.leadId));
        if (_editing != null) _edit(null);
      }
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
    final Offer? pending = mine.value?.where((o) => o.isPending).firstOrNull;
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
                      for (final Offer o in value) ...<Widget>[
                        _MyOfferTile(
                            offer: o,
                            onWithdraw:
                                o.isPending && _editing == null && !_sending
                                    ? () => _withdraw(context, ref, o)
                                    : null),
                        QuotePanel(offer: o),
                        if (open && o.canRevise && _editing == null)
                          OutlinedButton(
                              onPressed: () => _edit(o),
                              child: const Text('Yeni fiyat öner')),
                      ],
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
          else if (pending == null || _editing != null)
            _OfferForm(
              prices: _prices,
              hours: _hours,
              exclusions: _exclusions,
              kind: _kind,
              editing: _editing,
              source: _source,
              onKind: (v) => setState(() => _kind = v),
              onCancel: () => _edit(null),
              onMessage: _source == null
                  ? _chooseMessage
                  : () => setState(() => _source = null),
              note: _note,
              duration: _duration,
              warranty: _warranty,
              errors: _errors,
              sending: _sending,
              priceKurus: _priceKurus,
              onPrice: (_) => setState(() {}),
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
    required this.prices,
    required this.hours,
    required this.exclusions,
    required this.kind,
    required this.onKind,
    required this.editing,
    required this.onCancel,
    required this.onMessage,
    required this.source,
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

  final List<TextEditingController> prices;
  final TextEditingController hours, exclusions;
  final String kind;
  final ValueChanged<String> onKind;
  final Offer? editing;
  final VoidCallback onCancel, onMessage;
  final ChatMessage? source;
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
          Text(editing == null ? 'Teklif ver' : 'Kesin fiyat değişikliği',
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          if (editing == null)
            SegmentedButton<String>(segments: const <ButtonSegment<String>>[
              ButtonSegment(value: 'FINAL', label: Text('Kesin fiyat')),
              ButtonSegment(value: 'ESTIMATE', label: Text('Tahmini fiyat')),
            ], selected: <String>{
              kind
            }, onSelectionChanged: (s) => onKind(s.first)),
          for (int i = 0; i < 4; i++)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                    controller: prices[i],
                    onChanged: onPrice,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: const [
                          'İşçilik (TL)',
                          'Malzeme (TL)',
                          'Yol (TL)',
                          'Vergi (TL)'
                        ][i],
                        errorText: errors['part$i'] ??
                            (i == 0 ? errors['price'] : null)))),
          const SizedBox(height: 10),
          Text(
              'Toplam ${UstanomiDomain.formatMoneyFromKurus(priceKurus)} · Teklif vermek ücretsiz'),
          if (editing != null)
            Text(
                'Önceki tutar ${UstanomiDomain.formatMoneyFromKurus(editing!.priceKurus)} · Müşteri onayına kadar değişmez.'),
          TextField(
              controller: hours,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: 'Fiyat geçerliliği (saat)',
                  helperText: 'En fazla 336 saat, talep kapanana kadar',
                  errorText: errors['hours'])),
          TextField(
              controller: exclusions,
              maxLength: 500,
              decoration: InputDecoration(
                  labelText: 'Kapsam dışı işler',
                  errorText: errors['exclusions'])),
          if (split != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  'Ödeme sonrası size geçecek '
                  '${UstanomiDomain.formatMoneyFromKurus(split.proPayoutKurus)}, '
                  'platform payı '
                  '${UstanomiDomain.formatMoneyFromKurus(split.platformFeeKurus)}',
                  style:
                      TextStyle(color: context.colors.textMuted, fontSize: 12)),
            ),
          const SizedBox(height: 12),
          if (editing == null) ...<Widget>[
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
                style:
                    TextStyle(color: context.colors.textMuted, fontSize: 13)),
            const SizedBox(height: 12),
          ] else ...<Widget>[
            TextButton(
                onPressed: sending ? null : onMessage,
                child: Text(source == null
                    ? 'Sohbetten mesaj seç'
                    : 'Seçilen mesajı kaldır')),
            if (source != null)
              Text(source!.body, maxLines: 2, overflow: TextOverflow.ellipsis),
            TextButton(
                onPressed: sending ? null : onCancel,
                child: const Text('Vazgeç')),
          ],
          TextField(
            controller: note,
            minLines: 3,
            maxLines: 6,
            maxLength: editing == null ? OfferDraft.maxNote : 500,
            decoration: InputDecoration(
                labelText:
                    editing == null ? 'Teklif açıklaması' : 'Değişiklik nedeni',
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
            label: Text(editing == null ? 'Teklif gönder' : 'Onaya gönder'),
          ),
        ]);
  }
}
