import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/router.dart' show UstanomiShell;
import '../../app/theme.dart';
import '../../core/ustanomi_domain.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import 'offer_models.dart';
import 'offers_screen.dart' show showCheckoutConsentSheet;
import 'quote_panel.dart';

enum OfferDetailMode { specialOffer, detail, alternative }

class OfferDetailResult {
  const OfferDetailResult({
    required this.offer,
    this.consent,
  });

  final Offer offer;
  final CheckoutConsent? consent;
}

String _tl(int kurus) {
  if (kurus % 100 == 0) {
    final String whole = '${kurus ~/ 100}';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write('.');
      out.write(whole[i]);
    }
    return '$out TL';
  }
  return UstanomiDomain.formatMoneyFromKurus(kurus);
}

String _formatSlot(int? start, int? end, String fallbackDuration) {
  if (start == null) {
    return fallbackDuration.isNotEmpty
        ? fallbackDuration
        : 'Yarın · 10.00 – 12.00';
  }
  final DateTime from = DateTime.fromMillisecondsSinceEpoch(start * 1000);
  final DateTime to = end != null
      ? DateTime.fromMillisecondsSinceEpoch(end * 1000)
      : from.add(const Duration(hours: 2));
  String hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';
  return '${from.day.toString().padLeft(2, '0')}.${from.month.toString().padLeft(2, '0')} · ${hhmm(from)} – ${hhmm(to)}';
}

/// 050 (Özel teklif), 051 (Teklif ayrıntısı), 052 (<Usta>’ın teklifi).
/// Preserves the exact selected [offer.offerId], [offer.proDisplayName], and
/// [offer.priceKurus] across forward (→ 051 → 053) and return (052 → 049) transitions.
class OfferDetailScreen extends StatelessWidget {
  const OfferDetailScreen({
    super.key,
    required this.offer,
    this.mode = OfferDetailMode.detail,
    this.leadTitle,
  });

  final Offer offer;
  final OfferDetailMode mode;
  final String? leadTitle;

  String get _firstName {
    final List<String> parts = offer.proDisplayName.trim().split(' ');
    return parts.isEmpty || parts.first.isEmpty ? 'Usta' : parts.first;
  }

  String get _appBarTitle => switch (mode) {
        OfferDetailMode.specialOffer => 'Özel teklif',
        OfferDetailMode.detail => 'Teklif ayrıntısı',
        OfferDetailMode.alternative => '$_firstName’ın teklifi',
      };

  String get _infoHint => switch (mode) {
        OfferDetailMode.specialOffer =>
          'Özel talepte tek teklif görüntülenir. Başka ustaya kendiliğinden açılmaz.',
        OfferDetailMode.detail =>
          'Örnekte işçilik ve ulaşım müşteriye sunulan fiyat kalemleridir.',
        OfferDetailMode.alternative =>
          'Alternatif teklifin fiyatı, kapsamı ve zamanı ayrı incelenir.',
      };

  String get _subHeading => switch (mode) {
        OfferDetailMode.specialOffer =>
          '${offer.proDisplayName} · ${(leadTitle ?? '').isNotEmpty ? leadTitle! : offer.category}',
        OfferDetailMode.detail ||
        OfferDetailMode.alternative =>
          '${offer.proDisplayName} · ${offer.proVerified ? 'Doğrulanmış usta' : offer.category}',
      };

  Future<void> _onPrimaryTap(BuildContext context) async {
    switch (mode) {
      case OfferDetailMode.specialOffer:
        final OfferDetailResult? res =
            await Navigator.of(context).push<OfferDetailResult>(
          MaterialPageRoute<OfferDetailResult>(
            builder: (_) => OfferDetailScreen(
              offer: offer,
              mode: OfferDetailMode.detail,
              leadTitle: leadTitle,
            ),
          ),
        );
        if (context.mounted && res != null) {
          Navigator.of(context).pop(res);
        }
      case OfferDetailMode.detail:
        final CheckoutConsent? consent =
            await showCheckoutConsentSheet(context, offer);
        if (context.mounted && consent != null) {
          Navigator.of(context)
              .pop(OfferDetailResult(offer: offer, consent: consent));
        }
      case OfferDetailMode.alternative:
        Navigator.of(context).pop(OfferDetailResult(offer: offer));
    }
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final GoRouter? router = GoRouter.maybeOf(context);
    final OfferQuote? q = offer.quote;
    final bool withdrawn =
        offer.state == 'WITHDRAWN' || q?.status == 'WITHDRAWN';
    final bool canProceed = switch (mode) {
      OfferDetailMode.specialOffer => !withdrawn && offer.isPending,
      OfferDetailMode.detail => !withdrawn && offer.isAcceptable,
      OfferDetailMode.alternative => true,
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        Navigator.of(context).pop(OfferDetailResult(offer: offer));
      },
      child: Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          backgroundColor: c.bgPrimary,
          leading: IconButton(
            tooltip: 'Geri',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () =>
                Navigator.of(context).pop(OfferDetailResult(offer: offer)),
          ),
          title: Text(_appBarTitle,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: <Widget>[
            IconButton(
              tooltip: 'Bilgi',
              icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
              onPressed: () => ScaffoldMessenger.maybeOf(context)
                  ?.showSnackBar(SnackBar(content: Text(_infoHint))),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                children: <Widget>[
                  // Dark hero amount card matching 050/051/052 reference.
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1710),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Teklif tutarı',
                          style: TextStyle(
                            color: Color(0xFFD6CEC2),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _tl(offer.priceKurus),
                          key: const Key('offer-detail-amount'),
                          style: UstanomiTokens.tabularMono.copyWith(
                            color: c.cta,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _subHeading,
                    key: const Key('offer-detail-pro'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Material(
                    color: c.bgSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: c.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _buildCardRows(context, c, q),
                  ),
                  if (withdrawn) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      'Bu teklif geri çekildi; müşteri artık seçemez.',
                      key: const Key('offer-withdrawn-notice'),
                      style: TextStyle(
                        color: c.accentCoral,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (q != null &&
                      (withdrawn ||
                          offer.proposal != null ||
                          offer.versions.length > 1)) ...<Widget>[
                    const SizedBox(height: 12),
                    QuotePanel(offer: offer, customer: !withdrawn),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                key: Key(switch (mode) {
                  OfferDetailMode.specialOffer => 'special-offer-inspect',
                  OfferDetailMode.detail => 'offer-detail-checkout',
                  OfferDetailMode.alternative => 'offer-detail-return',
                }),
                onPressed: canProceed ? () => _onPrimaryTap(context) : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
                child: Text(switch (mode) {
                  OfferDetailMode.specialOffer => 'Teklifi incele',
                  OfferDetailMode.detail => 'Ödemeye geç',
                  OfferDetailMode.alternative => 'Karşılaştırmaya dön',
                }),
              ),
            ),
          ],
        ),
        bottomNavigationBar: router == null
            ? null
            : FloatingNavBar(
                items: UstanomiShell.tabs,
                selectedIndex: 2,
                onSelect: (int idx) {
                  switch (idx) {
                    case 0:
                      router.go('/feed');
                    case 1:
                      router.go('/explore');
                    case 2:
                      router.go(kInboxPath);
                    case 3:
                      router.go('/profile');
                  }
                },
                onAction: () => showCreateSheet(context),
                actionTooltip: 'Oluştur',
              ),
      ),
    );
  }

  Widget _buildCardRows(BuildContext context, UstanomiColors c, OfferQuote? q) {
    Widget divider() =>
        Divider(height: 1, indent: 16, endIndent: 16, color: c.borderSubtle);
    if (mode == OfferDetailMode.specialOffer) {
      return Column(
        children: <Widget>[
          ListTile(
            leading: Icon(Icons.access_time_rounded, color: c.textMuted),
            title: Text(
              _formatSlot(q?.slotStart, q?.slotEnd, 'Yarın · 10.00'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              offer.estimatedDuration.isNotEmpty
                  ? offer.estimatedDuration
                  : '2 saat',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
          ),
          divider(),
          ListTile(
            leading: Icon(Icons.build_outlined, color: c.textMuted),
            title: Text(
              offer.proposalNote.isNotEmpty
                  ? offer.proposalNote
                  : 'Üç kapak montajı',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Ulaşım dahil · ${offer.warrantyLabel}',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
          ),
          divider(),
          ListTile(
            leading:
                Icon(Icons.chat_bubble_outline_rounded, color: c.textMuted),
            title: const Text('Ayrıntıları sor',
                style: TextStyle(fontWeight: FontWeight.w600)),
            trailing: Icon(Icons.chevron_right_rounded, color: c.textMuted),
            onTap: offer.proUserId > 0 && GoRouter.maybeOf(context) != null
                ? () => context.push('/messages/new/${offer.proUserId}')
                : null,
          ),
        ],
      );
    }

    if (mode == OfferDetailMode.alternative) {
      return Column(
        children: <Widget>[
          ListTile(
            leading: Icon(Icons.credit_card_outlined, color: c.textMuted),
            title: const Text('İşçilik ve ulaşım',
                style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(_tl(offer.priceKurus),
                style: TextStyle(color: c.textMuted, fontSize: 13)),
          ),
          divider(),
          ListTile(
            leading: Icon(Icons.access_time_rounded, color: c.textMuted),
            title: Text(
              _formatSlot(q?.slotStart, q?.slotEnd, offer.estimatedDuration),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          divider(),
          ListTile(
            leading: Icon(Icons.build_outlined, color: c.textMuted),
            title: Text(
              offer.proposalNote.isNotEmpty
                  ? offer.proposalNote
                  : (leadTitle ?? 'Kapsam detayları'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(offer.warrantyLabel,
                style: TextStyle(color: c.textMuted, fontSize: 13)),
          ),
        ],
      );
    }

    final int laborKurus = q?.laborKurus ?? offer.priceKurus;
    final int travelKurus = q?.travelKurus ?? 0;
    final int materialKurus = q?.materialKurus ?? 0;
    return Column(
      children: <Widget>[
        ListTile(
          leading: Icon(Icons.credit_card_outlined, color: c.textMuted),
          title: const Text('İşçilik',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_tl(laborKurus),
              style: TextStyle(color: c.textMuted, fontSize: 13)),
        ),
        divider(),
        ListTile(
          leading: Icon(Icons.location_on_outlined, color: c.textMuted),
          title: const Text('Ulaşım',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            travelKurus > 0 ? _tl(travelKurus) : 'Dahil',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
        divider(),
        ListTile(
          leading: Icon(Icons.build_outlined, color: c.textMuted),
          title: const Text('Malzeme',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            materialKurus > 0
                ? '${_tl(materialKurus)} · Dahil'
                : 'Müşteriden · Ek ücret yok',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
        divider(),
        ListTile(
          leading: Icon(Icons.access_time_rounded, color: c.textMuted),
          title: const Text('Randevu',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            _formatSlot(q?.slotStart, q?.slotEnd, offer.estimatedDuration),
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
      ],
    );
  }
}
