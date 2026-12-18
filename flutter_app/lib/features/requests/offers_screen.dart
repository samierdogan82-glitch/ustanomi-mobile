import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../legal/legal_texts.dart';
import '../payments/payment_return.dart';
import '../payments/three_d_secure_screen.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';
import 'quote_panel.dart';

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

/// Compare offers on one lead and accept one into escrow.
class OffersScreen extends ConsumerStatefulWidget {
  const OffersScreen({super.key, required this.leadId, this.leadTitle});

  final int leadId;
  final String? leadTitle;

  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  OfferSort _sort = OfferSort.price;

  /// The offer the bottom bar will accept; defaults to the cheapest.
  int? _selectedId;

  Future<void> _confirmAndAccept(Offer offer) async {
    if (!offer.isAcceptable) {
      ref.invalidate(offersProvider(widget.leadId));
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Güncel fiyatı kontrol edin.')));
      return;
    }
    final CheckoutConsent? consent =
        await showCheckoutConsentSheet(context, offer);
    if (consent == null || !mounted) return;

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    try {
      final CheckoutResult r = await ref
          .read(offersRepositoryProvider)
          .accept(offer, consent: consent);
      // 3DS required (PayTR): the server callback
      // (api/payment_webhook_paytr.php) holds the money or, on failure,
      // reopens the lead. The return URL only tells us what to say.
      if (r.requiresAction) {
        if (!isPaymentStartUrl(r.paymentUrl)) {
          throw ApiException('Güvenli ödeme bağlantısı alınamadı.');
        }
        if (!mounted) return;
        final PaymentReturnResult? result =
            await Navigator.of(context, rootNavigator: true)
                .push(MaterialPageRoute<PaymentReturnResult>(
          builder: (_) => ThreeDSecureScreen(
            paymentUrl: r.paymentUrl!,
            returnBaseUrl: r.returnBaseUrl,
          ),
        ));
        if (!mounted) return;
        ref.invalidate(offersProvider(widget.leadId));
        ref.invalidate(leadsProvider);
        final bool verifying = result == PaymentReturnResult.ok;
        messenger.showSnackBar(SnackBar(
          content: Text(paymentReturnMessage(result)),
          backgroundColor: verifying ? null : context.colors.accentCoral,
          action: verifying
              ? SnackBarAction(
                  label: 'İşlerim',
                  onPressed: () {
                    if (mounted) context.push('/jobs');
                  })
              : null,
        ));
        return;
      }
      HapticFeedback.mediumImpact();
      ref.invalidate(offersProvider(widget.leadId));
      ref.read(leadsProvider.notifier).markOfferAccepted(widget.leadId);
      messenger.showSnackBar(SnackBar(
        content: Text(
            '${_tl(r.totalKurus)} ödeme alındı. Ödemen iş onaylanana kadar PayTR\'de bekler.'),
        action: SnackBarAction(
            label: 'İşlerim',
            onPressed: () {
              if (mounted) context.push('/jobs');
            }),
      ));
    } on ApiException catch (e) {
      if (mounted && e.statusCode == 409) {
        ref.invalidate(offersProvider(widget.leadId));
      }
      messenger.showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: errorColor));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Offer>> offers =
        ref.watch(offersProvider(widget.leadId));
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: context.colors.bgPrimary,
        title: Text(widget.leadTitle ?? 'Teklifler',
            overflow: TextOverflow.ellipsis),
      ),
      body: offers.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text(userMessage(e),
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textMuted)),
            TextButton(
              onPressed: () => ref.invalidate(offersProvider(widget.leadId)),
              child: const Text('Tekrar dene'),
            ),
          ]),
        ),
        data: (List<Offer> list) {
          if (list.isEmpty) {
            return const Center(
              child: EmptyState(
                icon: Icons.hourglass_empty_rounded,
                title: 'Henüz teklif yok.',
                message:
                    'Uzmanlar talebinizi görünce teklifler burada listelenecek. Gelince bildirim alırsınız.',
              ),
            );
          }
          final List<Offer> sorted = sortOffers(list, _sort);
          final int cheapest = list
              .map((Offer o) => o.priceKurus)
              .reduce((int a, int b) => a < b ? a : b);
          final int highest = list
              .map((Offer o) => o.priceKurus)
              .reduce((int a, int b) => a > b ? a : b);
          final double bestRating = list
              .where((Offer o) => o.hasRating)
              .fold<double>(0,
                  (double m, Offer o) => o.proRating! > m ? o.proRating! : m);
          final bool anyAccepted = list.any((Offer o) => o.isAccepted);
          final List<Offer> acceptable = anyAccepted
              ? const <Offer>[]
              : list.where((Offer o) => o.isAcceptable).toList();
          Offer? selected;
          if (acceptable.isNotEmpty) {
            selected = acceptable.firstWhere(
                (Offer o) => o.offerId == _selectedId,
                orElse: () => sortOffers(acceptable, OfferSort.price).first);
          }
          return Column(children: <Widget>[
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    ref.refresh(offersProvider(widget.leadId).future),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: <Widget>[
                    if (list.first.leadState == 'EXPIRED' ||
                        list.first.leadState == 'CANCELLED')
                      ListTile(
                        title: Text(list.first.leadState == 'EXPIRED'
                            ? 'Talebin süresi doldu.'
                            : 'Talep iptal edildi.'),
                        subtitle: const Text(
                            'Yeni fiyat almak için talep oluşturun.'),
                        trailing: TextButton(
                            onPressed: () => context.push('/requests/new'),
                            child: const Text('Yeni talep')),
                      ),
                    _OffersSummary(
                      count: list.length,
                      cheapest: cheapest,
                      highest: highest,
                      accepted: anyAccepted,
                    ),
                    const SizedBox(height: 12),
                    Text('${list.length} teklif',
                        style: TextStyle(color: context.colors.textMuted)),
                    const SizedBox(height: 8),
                    // Full width: three sort options fit on a small phone.
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<OfferSort>(
                        segments: const <ButtonSegment<OfferSort>>[
                          ButtonSegment<OfferSort>(
                              value: OfferSort.price, label: Text('Fiyat')),
                          ButtonSegment<OfferSort>(
                              value: OfferSort.rating, label: Text('Puan')),
                          ButtonSegment<OfferSort>(
                              value: OfferSort.warranty,
                              label: Text('Garanti')),
                        ],
                        selected: <OfferSort>{_sort},
                        showSelectedIcon: false,
                        onSelectionChanged: (Set<OfferSort> s) =>
                            setState(() => _sort = s.first),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final Offer o in sorted) ...<Widget>[
                      EntranceAnimation(
                          index: sorted.indexOf(o),
                          child: _OfferCard(
                            offer: o,
                            isCheapest: o.isAcceptable &&
                                o.priceKurus == cheapest &&
                                list.length > 1,
                            isTopRated: list.length > 1 &&
                                o.hasRating &&
                                o.proRating == bestRating,
                            selectable: acceptable.contains(o),
                            selected: selected?.offerId == o.offerId,
                            onSelect: () =>
                                setState(() => _selectedId = o.offerId),
                          )),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
            if (selected != null)
              _AcceptBar(
                offer: selected,
                onAccept: () => _confirmAndAccept(selected!),
              ),
          ]);
        },
      ),
    );
  }
}

/// Range and the escrow promise, above the list.
class _OffersSummary extends StatelessWidget {
  const _OffersSummary({
    required this.count,
    required this.cheapest,
    required this.highest,
    required this.accepted,
  });

  final int count;
  final int cheapest;
  final int highest;
  final bool accepted;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          // Night backdrop in dark; a plain raised surface in light, so the
          // text on it stays readable.
          gradient: Theme.of(context).brightness == Brightness.dark
              ? UstanomiTokens.nightGradient
              : null,
          color: Theme.of(context).brightness == Brightness.dark
              ? null
              : context.colors.bgElevated,
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
          border: Border.all(color: context.colors.borderSubtle),
        ),
        child: Row(children: <Widget>[
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                      count > 1 && cheapest != highest
                          ? '${_tl(cheapest)} – ${_tl(highest)}'
                          : _tl(cheapest),
                      style: UstanomiTokens.tabularMono.copyWith(fontSize: 18)),
                  const SizedBox(height: 4),
                  Text(
                      accepted
                          ? 'Bir teklif kabul edildi; iş İşlerim\'de.'
                          : 'Ödemen iş onaylanana kadar PayTR\'de bekler.',
                      style: TextStyle(
                          color: context.colors.textMuted,
                          fontSize: 12.5,
                          height: 1.4)),
                ]),
          ),
          const SizedBox(width: 12),
          Icon(Icons.lock_outline_rounded,
              color: context.colors.accentSecondary, size: 28),
        ]),
      );
}

/// The single primary action: accept the selected offer.
class _AcceptBar extends StatelessWidget {
  const _AcceptBar({required this.offer, required this.onAccept});
  final Offer offer;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: context.colors.bgSurface,
          border: Border(top: BorderSide(color: context.colors.borderSubtle)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(children: <Widget>[
            Expanded(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(offer.proDisplayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.colors.textMuted, fontSize: 12.5)),
                    Text(_tl(offer.priceKurus),
                        style:
                            UstanomiTokens.tabularMono.copyWith(fontSize: 18)),
                  ]),
            ),
            FilledButton(
              key: const Key('offer-accept'),
              onPressed: onAccept,
              style: FilledButton.styleFrom(
                  minimumSize: const Size(150, 50),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15)),
              child: const Text('Teklifi kabul et'),
            ),
          ]),
        ),
      );
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.isCheapest,
    required this.isTopRated,
    required this.selectable,
    required this.selected,
    required this.onSelect,
  });

  final Offer offer;
  final bool isCheapest;
  final bool isTopRated;
  final bool selectable;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final Color border = offer.isAccepted
        ? context.colors.accentSecondary
        : (selected ? context.colors.accentAmber : context.colors.borderSubtle);
    final String initial = offer.proDisplayName.trim().isEmpty
        ? '?'
        : offer.proDisplayName.trim().characters.first.toUpperCase();
    return Semantics(
      selected: selected,
      button: selectable,
      child: Material(
        color: context.colors.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
          side: BorderSide(
              color: border, width: selected || offer.isAccepted ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selectable ? onSelect : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(children: <Widget>[
                    CircleAvatar(
                      radius: 22,
                      backgroundColor:
                          context.colors.accentAmber.withValues(alpha: 0.18),
                      child: Text(initial,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                              color: context.colors.amberText)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(children: <Widget>[
                              Flexible(
                                child: Text(offer.proDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16)),
                              ),
                              if (offer.proVerified) ...<Widget>[
                                const SizedBox(width: 4),
                                const Icon(Icons.verified,
                                    size: 16,
                                    color: UstanomiTokens.verified,
                                    semanticLabel: 'Doğrulanmış uzman'),
                              ],
                            ]),
                            const SizedBox(height: 2),
                            _TrustLine(offer: offer),
                          ]),
                    ),
                    if (selectable)
                      Icon(
                          selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: selected
                              ? context.colors.amberText
                              : context.colors.textMuted),
                  ]),
                  const SizedBox(height: 12),
                  Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(_tl(offer.priceKurus),
                                style: UstanomiTokens.tabularMono
                                    .copyWith(fontSize: 24)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (offer.isAccepted)
                          const Flexible(
                              child: StatusChip('Kabul edildi',
                                  tone: StatusTone.success))
                        else if (isCheapest)
                          const Flexible(
                              child: StatusChip('En uygun',
                                  tone: StatusTone.progress,
                                  icon: Icons.trending_down_rounded))
                        else if (isTopRated)
                          const Flexible(
                              child: StatusChip('En yüksek puan',
                                  tone: StatusTone.info,
                                  icon: Icons.star_rounded)),
                      ]),
                  const SizedBox(height: 10),
                  Wrap(spacing: 14, runSpacing: 6, children: <Widget>[
                    if (offer.estimatedDuration.isNotEmpty)
                      _Meta(
                          icon: Icons.schedule, text: offer.estimatedDuration),
                    if (offer.warrantyLabel.isNotEmpty)
                      _Meta(
                          icon: Icons.verified_user_outlined,
                          text: offer.warrantyLabel),
                  ]),
                  if (selected) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(warrantyDetails(offer.warrantyLabel),
                        style: TextStyle(
                            color: context.colors.textMuted, fontSize: 13)),
                  ],
                  QuotePanel(offer: offer, customer: true),
                  if (offer.proposalNote.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.colors.bgElevated.withValues(alpha: 0.6),
                        borderRadius:
                            BorderRadius.circular(UstanomiTokens.radiusSm),
                      ),
                      child: Text('"${offer.proposalNote}"',
                          style: TextStyle(
                              color: context.colors.textPrimary,
                              fontSize: 13.5,
                              height: 1.4)),
                    ),
                  ],
                  if (offer.proHandle != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () =>
                            context.push('/pro/${offer.proHandle}'),
                        icon:
                            const Icon(Icons.person_search_outlined, size: 18),
                        label: const Text('Profili ve işleri gör'),
                      ),
                    ),
                ]),
          ),
        ),
      ),
    );
  }
}

/// "★ 4,9 (38) · 41 iş tamamladı" or "Yeni uzman".
class _TrustLine extends StatelessWidget {
  const _TrustLine({required this.offer});
  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final TextStyle muted =
        TextStyle(color: context.colors.textMuted, fontSize: 13);
    return Text.rich(
      TextSpan(children: <InlineSpan>[
        if (offer.hasRating) ...<InlineSpan>[
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.star_rounded,
                size: 15, color: context.colors.accentAmber),
          ),
          TextSpan(
              text:
                  ' ${offer.proRating!.toStringAsFixed(1).replaceAll('.', ',')} (${offer.proRatingCount})',
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        ],
        if (offer.proCompletedJobs > 0)
          TextSpan(
              text:
                  '${offer.hasRating ? ' · ' : ''}${offer.proCompletedJobs} iş tamamladı',
              style: muted),
        if (!offer.hasRating && offer.proCompletedJobs == 0)
          TextSpan(text: 'Yeni uzman', style: muted),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Opens the "Onay" sheet on the root navigator (so it covers the floating
/// tab bar). Resolves with the ticked consents, or null when dismissed.
Future<CheckoutConsent?> showCheckoutConsentSheet(
    BuildContext context, Offer offer) {
  return showModalBottomSheet<CheckoutConsent>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    builder: (BuildContext context) => CheckoutConsentSheet(offer: offer),
  );
}

/// Shows exactly where the money goes before the customer commits, and
/// collects the two legally required ticks (Ön Bilgilendirme Formu,
/// Mesafeli Hizmet Sözleşmesi). "Onayla ve öde" stays disabled until both
/// are checked; pops a [CheckoutConsent] on confirm.
class CheckoutConsentSheet extends StatefulWidget {
  const CheckoutConsentSheet({super.key, required this.offer});
  final Offer offer;

  @override
  State<CheckoutConsentSheet> createState() => _CheckoutConsentSheetState();
}

class _CheckoutConsentSheetState extends State<CheckoutConsentSheet> {
  bool _preInfo = false;
  bool _contract = false;

  @override
  Widget build(BuildContext context) {
    final Offer offer = widget.offer;
    final EscrowSplitResult s =
        UstanomiDomain.calculateEscrowSplitKurus(offer.priceKurus);
    final CheckoutConsent consent = CheckoutConsent(
        preInfoAccepted: _preInfo, distanceContractAccepted: _contract);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Onay',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                  '${offer.proDisplayName} · ${offer.estimatedDuration}'
                  '${offer.warrantyLabel.isNotEmpty ? ' · ${offer.warrantyLabel}' : ''}',
                  style:
                      TextStyle(color: context.colors.textMuted, fontSize: 13)),
              const SizedBox(height: 16),
              Text(warrantyDetails(offer.warrantyLabel)),
              QuotePanel(offer: offer, checkout: true),
              const SizedBox(height: 12),
              _Row(label: 'Toplam', value: _tl(s.totalKurus), strong: true),
              _Row(
                  label: 'Uzmana aktarılacak (%88)',
                  value: _tl(s.proPayoutKurus)),
              _Row(
                  label: 'Ustanomi hizmet bedeli (%12)',
                  value: _tl(s.platformFeeKurus)),
              const SizedBox(height: 12),
              Text(
                'Teslimi onaylayana kadar ödeme bekler. Yanıt vermezsen teslim incelemeye alınır. '
                'İş başlamadan İşlerim üzerinden tam iadeyle iptal edebilirsin. Erken başlama için ayrı onayın gerekir.',
                style: TextStyle(color: context.colors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              _ConsentTick(
                offer: offer,
                checkboxKey: const Key('consent-pre-info'),
                value: _preInfo,
                onChanged: (bool v) => setState(() => _preInfo = v),
                slug: kPreInfoForm.slug,
                linkLabel: 'Ön Bilgilendirme Formu\'nu',
                tail: 'okudum, onaylıyorum',
              ),
              _ConsentTick(
                offer: offer,
                checkboxKey: const Key('consent-contract'),
                value: _contract,
                onChanged: (bool v) => setState(() => _contract = v),
                slug: kDistanceContract.slug,
                linkLabel: 'Mesafeli Hizmet Sözleşmesi\'ni',
                tail: 'okudum, kabul ediyorum',
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('checkout-confirm'),
                onPressed: consent.isComplete
                    ? () => Navigator.of(context).pop(consent)
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: context.colors.accentAmber,
                  foregroundColor: context.colors.onAccent,
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: Text('Onayla ve öde · ${_tl(s.totalKurus)}'),
              ),
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Vazgeç')),
            ]),
      ),
    );
  }
}

/// Checkbox + "<link> <tail>" row; the link opens /legal/<slug> on the root
/// navigator, tapping the rest of the text toggles the box.
class _ConsentTick extends StatelessWidget {
  const _ConsentTick({
    required this.offer,
    required this.checkboxKey,
    required this.value,
    required this.onChanged,
    required this.slug,
    required this.linkLabel,
    required this.tail,
  });

  final Offer offer;
  final Key checkboxKey;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String slug;
  final String linkLabel;
  final String tail;

  @override
  Widget build(BuildContext context) {
    const TextStyle base = TextStyle(fontSize: 13, height: 1.4);
    final TextStyle link = TextStyle(
        color: context.colors.amberText,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        decoration: TextDecoration.underline,
        decorationColor: context.colors.amberText);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Checkbox(
          key: checkboxKey,
          value: value,
          onChanged: (bool? v) => onChanged(v ?? false),
          activeColor: context.colors.accentAmber,
          checkColor: context.colors.onAccent,
          semanticLabel: '$linkLabel $tail',
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => onChanged(!value),
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: <Widget>[
                  Semantics(
                    link: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.push('/legal/$slug', extra: offer),
                      child: Text(linkLabel, style: link),
                    ),
                  ),
                  Text(tail, style: base),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.strong = false});
  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: <Widget>[
          Expanded(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: strong
                        ? context.colors.textPrimary
                        : context.colors.textMuted)),
          ),
          const SizedBox(width: 12),
          Text(value,
              style: UstanomiTokens.tabularMono
                  .copyWith(fontSize: strong ? 18 : 14)),
        ]),
      );
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(icon, size: 15, color: context.colors.textMuted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: context.colors.textMuted)),
        ),
      ]);
}
