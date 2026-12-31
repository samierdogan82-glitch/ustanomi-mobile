import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import 'offer_models.dart';
import 'offers_repository.dart';

String _money(int amount) => UstanomiDomain.formatMoneyFromKurus(amount);
String _date(int seconds) {
  final DateTime d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

class QuotePanel extends ConsumerStatefulWidget {
  const QuotePanel(
      {super.key,
      required this.offer,
      this.customer = false,
      this.checkout = false});
  final Offer offer;
  final bool customer, checkout;

  @override
  ConsumerState<QuotePanel> createState() => _QuotePanelState();
}

class _QuotePanelState extends ConsumerState<QuotePanel> {
  bool _busy = false;

  Future<void> _decide(bool approve) async {
    final Offer o = widget.offer;
    setState(() => _busy = true);
    try {
      await ref.read(offersRepositoryProvider).decide(o, approve: approve);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve
              ? 'Yeni fiyat onaylandı. Ödeme için teklifi kontrol edin.'
              : 'Değişiklik reddedildi. Önceki fiyat korundu.')));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) {
        ref.invalidate(offersProvider(o.leadId));
        ref.invalidate(myOffersProvider(o.leadId));
        ref.invalidate(myAllOffersProvider);
        setState(() => _busy = false);
      }
    }
  }

  Widget _details(OfferQuote q) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(
            'Sürüm ${q.version} · ${q.kind == 'FINAL' ? 'Kesin fiyat' : 'Tahmini fiyat'} · ${_money(q.totalKurus)}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
            'İşçilik ${_money(q.laborKurus)} · Malzeme ${_money(q.materialKurus)}\nYol ${_money(q.travelKurus)} · Vergi ${_money(q.taxKurus)}'),
        Text('Kapsam dışı işler: ${q.exclusions}'),
        if (q.changeNote.isNotEmpty) Text('Değişiklik: ${q.changeNote}'),
        Text('Fiyatın son geçerlilik zamanı: ${_date(q.validUntil)}'),
      ]);

  @override
  Widget build(BuildContext context) {
    final Offer o = widget.offer;
    final bool withdrawn =
        o.state == 'WITHDRAWN' || o.quote?.status == 'WITHDRAWN';
    final OfferQuote? q = o.quote;
    if (q == null) return const Text('Geçerli sürüm yok. Teklif yenilenmeli.');
    final OfferQuote? p = o.proposal;
    final int delta = (p?.totalKurus ?? q.totalKurus) - q.totalKurus;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (withdrawn)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Bu teklif geri çekildi; müşteri artık seçemez.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              _details(q),
              if (q.slotStart != null && q.slotEnd != null)
                Text('Randevu: ${_date(q.slotStart!)} – ${_date(q.slotEnd!)}'),
              if (!withdrawn && o.isOpen && (q.expired || q.kind == 'ESTIMATE'))
                Text(q.expired
                    ? 'Fiyatın süresi doldu. Yeni teklif gerekli.'
                    : 'Ödeme için kesin fiyat gerekli.'),
              if (!withdrawn && p != null && o.isOpen) ...<Widget>[
                const Divider(),
                if (p.expired)
                  const Text('Değişiklik önerisinin süresi doldu.')
                else ...<Widget>[
                  Text(
                      'Onay bekliyor · Fark ${delta > 0 ? '+' : delta < 0 ? '−' : ''}${_money(delta.abs())}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  _details(p),
                  if (widget.customer) ...<Widget>[
                    const Text(
                        'Onay yalnızca fiyatı günceller. Ödeme ayrı yapılır.'),
                    Wrap(spacing: 8, children: <Widget>[
                      FilledButton(
                          onPressed: _busy ? null : () => _decide(true),
                          child: const Text('Yeni fiyatı onayla')),
                      TextButton(
                          onPressed: _busy ? null : () => _decide(false),
                          child: const Text('Değişikliği reddet')),
                    ]),
                  ],
                ],
              ],
              if (!widget.checkout &&
                  o.versions.any((v) =>
                      v.version != q.version &&
                      v != p &&
                      v.status != 'PROPOSED'))
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Önceki sürümler'),
                    children: <Widget>[
                      for (final v in o.versions)
                        if (v.status == 'REPLACED' ||
                            v.status == 'DECLINED' ||
                            v.status == 'EXPIRED')
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(v.status == 'REPLACED'
                                  ? 'Önceki fiyat'
                                  : v.status == 'DECLINED'
                                      ? 'Reddedildi'
                                      : 'Süresi doldu'),
                              subtitle: _details(v)),
                    ]),
            ]));
  }
}
