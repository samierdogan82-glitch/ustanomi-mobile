import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/motion.dart';
import '../../app/router.dart' show UstanomiShell;
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../legal/legal_texts.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../payments/payment_return.dart';
import '../payments/three_d_secure_screen.dart';
import 'lead_models.dart';
import 'leads_repository.dart';
import 'offer_detail_screen.dart';
import 'offer_models.dart';
import 'offers_repository.dart';
import 'quote_panel.dart';

String _tl(int kurus) => UstanomiDomain.formatMoneyFromKurus(kurus);

String? _proSampleAvatar(Offer offer) {
  final String h = (offer.proHandle ?? '').toLowerCase();
  if (h == 'emre.marangoz' || offer.proDisplayName.startsWith('Emre Yılmaz')) {
    return 'assets/brand/ustanomi_hero_marangoz.png';
  }
  if (h == 'burak.mobilya' || offer.proDisplayName.startsWith('Burak Kaya')) {
    return 'assets/brand/ustanomi_sample_mehmet.png';
  }
  if (h.startsWith('ayse.') || offer.proDisplayName.startsWith('Ayşe')) {
    return 'assets/brand/ustanomi_sample_ayse.png';
  }
  if (h.startsWith('mehmet.') || offer.proDisplayName.startsWith('Mehmet')) {
    return 'assets/brand/ustanomi_sample_mehmet.png';
  }
  return null;
}

List<Offer> _syntheticOffers049(int leadId, {required bool accepted}) => <Offer>[
      Offer(
        offerId: 501,
        leadId: leadId,
        proUserId: 101,
        subMerchantId: 'demo_sm_emre',
        proDisplayName: 'Emre Yılmaz',
        proHandle: 'emre.marangoz',
        category: 'Mobilya Montaj',
        priceKurus: 250000,
        estimatedDuration: 'Yarın, 10.00',
        warrantyLabel: 'Ek garanti yok',
        proposalNote: 'İşçilik ve ulaşım dahil',
        state: accepted ? 'ACCEPTED' : 'PENDING',
        leadTitle: 'Dolap montajı',
        leadState: accepted ? 'OFFER_ACCEPTED' : 'OPEN_FOR_OFFERS',
        proRating: 4.9,
        proRatingCount: 86,
        proVerified: true,
        proCompletedJobs: 128,
        quote: const OfferQuote(
          version: 1,
          status: 'CURRENT',
          validUntil: 4102444800,
          kind: 'FINAL',
          laborKurus: 235000,
          materialKurus: 0,
          travelKurus: 15000,
          taxKurus: 0,
          totalKurus: 250000,
          exclusions: 'Malzeme müşteriden · Ek ücret yok',
        ),
      ),
      Offer(
        offerId: 502,
        leadId: leadId,
        proUserId: 105,
        subMerchantId: 'demo_sm_burak',
        proDisplayName: 'Burak Kaya',
        proHandle: 'burak.mobilya',
        category: 'Mobilya Montaj',
        priceKurus: 275000,
        estimatedDuration: 'Cuma, 14.00',
        warrantyLabel: 'Ek garanti yok',
        proposalNote: 'İşçilik ve ulaşım dahil',
        state: accepted ? 'REJECTED' : 'PENDING',
        leadTitle: 'Dolap montajı',
        leadState: accepted ? 'OFFER_ACCEPTED' : 'OPEN_FOR_OFFERS',
        proRating: 4.8,
        proRatingCount: 64,
        proVerified: true,
        proCompletedJobs: 96,
        quote: const OfferQuote(
          version: 1,
          status: 'CURRENT',
          validUntil: 4102444800,
          kind: 'FINAL',
          laborKurus: 260000,
          materialKurus: 0,
          travelKurus: 15000,
          taxKurus: 0,
          totalKurus: 275000,
          exclusions: 'Malzeme müşteriden · Ek ücret yok',
        ),
      ),
    ];

/// Matches the single valid live offer for a targeted [lead] using
/// `lead.leadId` and `lead.targetProUserId`. Never falls back to another pro,
/// another lead, or an arbitrary first item when missing or ambiguous.
Offer? matchSpecialOffer(Lead? lead, List<Offer> offers) {
  if (lead == null || lead.leadId <= 0) return null;
  final int? targetProId = lead.targetProUserId;
  if (targetProId == null || targetProId <= 0) return null;
  final List<Offer> matches = offers
      .where((Offer o) =>
          o.offerId > 0 &&
          o.leadId == lead.leadId &&
          o.proUserId > 0 &&
          o.proUserId == targetProId &&
          (o.isPending || o.isAccepted))
      .toList(growable: false);
  return matches.length == 1 ? matches.single : null;
}

/// Compare offers on one lead and accept one into escrow.
class OffersScreen extends ConsumerStatefulWidget {
  const OffersScreen({
    super.key,
    required this.leadId,
    this.leadTitle,
    this.specialOnly = false,
    this.lead,
  });

  final int leadId;
  final String? leadTitle;
  final bool specialOnly;
  final Lead? lead;

  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  OfferSort _sort = OfferSort.price;

  /// The offer the bottom bar will accept; defaults to the cheapest.
  int? _selectedId;
  bool _accepting = false;
  bool _acceptedSample = false;

  Future<void> _submitWithConsent(Offer offer, CheckoutConsent consent) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Color errorColor = context.colors.accentCoral;
    if (ref.read(localSampleMediaProvider) &&
        ref.read(offersRepositoryProvider) is DemoOffersRepository) {
      HapticFeedback.mediumImpact();
      setState(() => _acceptedSample = true);
      messenger.showSnackBar(SnackBar(
        content: Text(
            '${_tl(offer.priceKurus)} ödeme alındı. Ödemen iş onaylanana kadar PayTR\'de bekler.'),
      ));
      return;
    }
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

  Future<void> _openOfferDetail(
      Offer offer, OfferDetailMode mode, String? leadTitle) async {
    final OfferDetailResult? result =
        await Navigator.of(context).push<OfferDetailResult>(
      MaterialPageRoute<OfferDetailResult>(
        builder: (_) => OfferDetailScreen(
          offer: offer,
          mode: mode,
          leadTitle: leadTitle,
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _selectedId = result.offer.offerId);
    if (result.consent != null && !_accepting) {
      _accepting = true;
      try {
        await _submitWithConsent(result.offer, result.consent!);
      } finally {
        _accepting = false;
      }
    }
  }

  Future<void> _openSortSheet() async {
    final OfferSort? picked = await showModalBottomSheet<OfferSort>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext ctx) {
        final UstanomiColors c = ctx.colors;
        Widget option(OfferSort s, String title, IconData icon) {
          final bool active = _sort == s;
          return ListTile(
            key: Key('sort-option-${s.name}'),
            leading: Icon(icon, color: active ? c.amberText : c.textMuted),
            title: Text(
              title,
              style: TextStyle(
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            trailing: active
                ? Icon(Icons.check_rounded, color: c.amberText)
                : null,
            onTap: () => Navigator.of(ctx).pop(s),
          );
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text(
                    'Teklifleri sırala',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                option(OfferSort.price, 'Fiyat (en düşük önce)',
                    Icons.payments_outlined),
                option(OfferSort.rating, 'Puan (en yüksek önce)',
                    Icons.star_outline_rounded),
                option(OfferSort.warranty, 'Garanti (en uzun önce)',
                    Icons.verified_user_outlined),
              ],
            ),
          ),
        );
      },
    );
    if (mounted && picked != null && picked != _sort) {
      setState(() => _sort = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool useSyntheticSample = localSample &&
        ref.watch(offersRepositoryProvider) is DemoOffersRepository;
    final AsyncValue<List<Offer>> offers = useSyntheticSample
        ? AsyncData<List<Offer>>(
            _syntheticOffers049(widget.leadId, accepted: _acceptedSample))
        : ref.watch(offersProvider(widget.leadId));
    final AsyncValue<List<Lead>>? leadsAsync =
        widget.lead != null ? null : ref.watch(leadsProvider);

    Lead? resolvedLead;
    if (widget.lead != null) {
      resolvedLead = widget.lead!.leadId == widget.leadId ? widget.lead! : null;
    } else if (leadsAsync != null && leadsAsync.hasValue) {
      final List<Lead> leadMatches = leadsAsync.value!
          .where((Lead l) => l.leadId == widget.leadId)
          .toList(growable: false);
      resolvedLead = leadMatches.length == 1 ? leadMatches.single : null;
    }

    final GoRouter? router = GoRouter.maybeOf(context);
    final bool leadLoading = leadsAsync != null && leadsAsync.isLoading;
    final bool leadError = leadsAsync != null && leadsAsync.hasError;

    if (leadLoading) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Teklifler',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const SkeletonList(),
      );
    }

    final bool requiresTargetedMatch =
        widget.specialOnly || (resolvedLead?.isTargeted ?? false);

    if (requiresTargetedMatch) {
      if (leadError || offers.hasError) {
        return _SpecialOfferUnavailable(
          title: 'Özel teklif doğrulanamadı',
          message:
              'Talep hedefi doğrulanamadığı için teklif gösterilmiyor.',
          onRetry: () {
            ref.invalidate(leadsProvider);
            ref.invalidate(offersProvider(widget.leadId));
          },
        );
      }
      if (offers.isLoading) {
        return Scaffold(
          backgroundColor: c.bgPrimary,
          appBar: AppBar(
            leading: backOrHome(context),
            backgroundColor: c.bgPrimary,
            title: const Text('Özel teklif',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          body: const SkeletonList(),
        );
      }
      final Offer? matchedSpecial = matchSpecialOffer(
        resolvedLead,
        offers.value ?? const <Offer>[],
      );
      if (matchedSpecial == null) {
        return const _SpecialOfferUnavailable(
          title: 'Özel teklif bulunamadı',
          message:
              'Talep kaydı veya hedef usta eşleşmesi eksik ya da belirsiz olduğu için başka teklif gösterilmiyor.',
        );
      }
      return OfferDetailScreen(
        offer: matchedSpecial,
        mode: OfferDetailMode.specialOffer,
        leadTitle:
            widget.leadTitle ?? resolvedLead?.serviceTitle ?? matchedSpecial.leadTitle,
      );
    }

    if (leadError) {
      return _SpecialOfferUnavailable(
        title: 'Talep bilgisi alınamadı',
        message: 'Teklifleri göstermeden önce talep kaydı doğrulanamadı.',
        onRetry: () => ref.invalidate(leadsProvider),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text('Teklifler',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          IconButton(
            key: const Key('offers-filter-button'),
            tooltip: 'Sıralama ve filtre',
            icon: Icon(Icons.filter_alt_outlined, color: c.textPrimary),
            onPressed: _openSortSheet,
          ),
        ],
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
                    if (localSample) ...<Widget>[
                      Row(
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: const SizedBox(
                              width: 68,
                              height: 56,
                              child: PosterImage(
                                url: 'assets/brand/ustanomi_sample_dolap.png',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  widget.leadTitle ?? 'Dolap montajı',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Selçuklu, Konya',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (!localSample) ...<Widget>[
                      if ((widget.leadTitle ?? resolvedLead?.serviceTitle ?? '')
                          .trim()
                          .isNotEmpty) ...<Widget>[
                        Text(
                          (widget.leadTitle ?? resolvedLead!.serviceTitle)
                              .trim(),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      _OffersSummary(
                        count: list.length,
                        cheapest: cheapest,
                        highest: highest,
                        accepted: anyAccepted,
                      ),
                      const SizedBox(height: 10),
                      Text('${list.length} teklif',
                          style: TextStyle(color: context.colors.textMuted)),
                    ],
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
                            compactCompare: localSample,
                            onSelect: () =>
                                setState(() => _selectedId = o.offerId),
                            onInspect: () => _openOfferDetail(
                              o,
                              selected?.offerId == o.offerId
                                  ? OfferDetailMode.detail
                                  : OfferDetailMode.alternative,
                              widget.leadTitle ?? o.leadTitle,
                            ),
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
                onInspect: () => _openOfferDetail(
                  selected!,
                  OfferDetailMode.detail,
                  widget.leadTitle ?? selected.leadTitle,
                ),
              ),
          ]);
        },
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

/// The primary action on the selected offer: inspect details (051).
class _AcceptBar extends StatelessWidget {
  const _AcceptBar({
    required this.offer,
    required this.onInspect,
  });

  final Offer offer;
  final VoidCallback onInspect;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.bgPrimary,
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Ödenecek tutar · ${offer.proDisplayName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _tl(offer.priceKurus),
                  key: const Key('accept-bar-price'),
                  style: UstanomiTokens.tabularMono
                      .copyWith(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('offer-inspect'),
                onPressed: onInspect,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15),
                ),
                child: const Text('Teklifi incele',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.isCheapest,
    required this.isTopRated,
    required this.selectable,
    required this.selected,
    required this.onSelect,
    required this.onInspect,
    this.compactCompare = false,
  });

  final Offer offer;
  final bool isCheapest;
  final bool isTopRated;
  final bool selectable;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onInspect;
  final bool compactCompare;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final Color border = offer.isAccepted
        ? c.accentSecondary
        : (selected ? c.cta : c.borderSubtle);
    final Color cardFill = selected
        ? c.accentAmber.withValues(alpha: 0.10)
        : c.bgSurface;
    final String initial = offer.proDisplayName.trim().isEmpty
        ? '?'
        : offer.proDisplayName.trim().characters.first.toUpperCase();
    final String? sampleAvatar = _proSampleAvatar(offer);
    return Semantics(
      selected: selected,
      button: selectable,
      child: Material(
        color: cardFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
              color: border, width: selected || offer.isAccepted ? 1.8 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selectable ? onSelect : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Semantics(
                        button: offer.proHandle != null,
                        label: offer.proHandle != null
                            ? '${offer.proDisplayName} profili'
                            : null,
                        child: InkWell(
                          key: Key('offer-card-profile-${offer.offerId}'),
                          customBorder: const CircleBorder(),
                          onTap: offer.proHandle != null
                              ? () => context.push('/pro/${offer.proHandle}')
                              : null,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: CircleAvatar(
                              radius: 22,
                              backgroundColor:
                                  c.accentAmber.withValues(alpha: 0.18),
                              child: sampleAvatar != null
                                  ? ClipOval(
                                      child: SizedBox(
                                        width: 44,
                                        height: 44,
                                        child: PosterImage(
                                          url: sampleAvatar,
                                          alignment: Alignment.topCenter,
                                          fallback: Center(
                                            child: Text(initial,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 18,
                                                    color: c.amberText)),
                                          ),
                                        ),
                                      ),
                                    )
                                  : Text(initial,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 18,
                                          color: c.amberText)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          offer.proDisplayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15.5),
                                        ),
                                      ),
                                      if (offer.proVerified) ...<Widget>[
                                        const SizedBox(width: 4),
                                        const Icon(Icons.verified,
                                            size: 16,
                                            color: UstanomiTokens.verified,
                                            semanticLabel:
                                                'Doğrulanmış uzman'),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _tl(offer.priceKurus),
                                  key: Key('offer-card-price-${offer.offerId}'),
                                  style: UstanomiTokens.tabularMono.copyWith(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            _TrustLine(offer: offer),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (offer.isAccepted ||
                      (!compactCompare && (isCheapest || isTopRated))) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        if (offer.isAccepted)
                          const StatusChip('Kabul edildi',
                              tone: StatusTone.success)
                        else if (!compactCompare && isCheapest)
                          const StatusChip('En uygun',
                              tone: StatusTone.progress,
                              icon: Icons.trending_down_rounded)
                        else if (!compactCompare && isTopRated)
                          const StatusChip('En yüksek puan',
                              tone: StatusTone.info, icon: Icons.star_rounded),
                      ],
                    ),
                  ],
                  if (!compactCompare) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(spacing: 14, runSpacing: 6, children: <Widget>[
                      if (offer.warrantyLabel.isNotEmpty)
                        _Meta(
                            icon: Icons.verified_user_outlined,
                            text: offer.warrantyLabel),
                    ]),
                    if (selected) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(warrantyDetails(offer.warrantyLabel),
                          style: TextStyle(
                              color: context.colors.textMuted, fontSize: 12.5)),
                    ],
                    QuotePanel(offer: offer, customer: true),
                  ],
                  if (offer.proposalNote.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      offer.proposalNote,
                      maxLines: compactCompare ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: <Widget>[
                            if (offer.estimatedDuration.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE3F3EA),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  offer.estimatedDuration,
                                  style: const TextStyle(
                                    color: Color(0xFF166534),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Ayrıntıyı incele',
                        child: IconButton(
                          key: Key('offer-card-inspect-${offer.offerId}'),
                          tooltip: 'Ayrıntıyı incele',
                          onPressed: onInspect,
                          constraints: const BoxConstraints(
                              minWidth: 44, minHeight: 44),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                        ),
                      ),
                    ],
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

/// Opens the "Ödeme onayı" sheet on the root navigator (so it covers the
/// floating tab bar). Resolves with the ticked consents, or null when dismissed.
Future<CheckoutConsent?> showCheckoutConsentSheet(
    BuildContext context, Offer offer) {
  final double maxH = MediaQuery.sizeOf(context).height * 0.68;
  return showModalBottomSheet<CheckoutConsent>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    constraints: BoxConstraints(maxHeight: maxH),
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
    final UstanomiColors c = context.colors;
    final EscrowSplitResult s =
        UstanomiDomain.calculateEscrowSplitKurus(offer.priceKurus);
    final CheckoutConsent consent = CheckoutConsent(
        preInfoAccepted: _preInfo, distanceContractAccepted: _contract);
    final double maxSheetH = MediaQuery.sizeOf(context).height * 0.68;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        key: const Key('checkout-consent-sheet'),
        constraints: BoxConstraints(maxHeight: maxSheetH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Ödeme onayı',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '${offer.proDisplayName} · Ödenecek tutar ${_tl(s.totalKurus)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Material(
                        color: c.bgPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: c.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Column(
                            children: <Widget>[
                              _ConsentTick(
                                offer: offer,
                                checkboxKey: const Key('consent-pre-info'),
                                value: _preInfo,
                                onChanged: (bool v) =>
                                    setState(() => _preInfo = v),
                                slug: kPreInfoForm.slug,
                                linkLabel: 'Ön Bilgilendirme Formu\'nu',
                                tail: 'okudum, onaylıyorum',
                              ),
                              Divider(
                                height: 1,
                                indent: 12,
                                endIndent: 12,
                                color: c.borderSubtle,
                              ),
                              _ConsentTick(
                                offer: offer,
                                checkboxKey: const Key('consent-contract'),
                                value: _contract,
                                onChanged: (bool v) =>
                                    setState(() => _contract = v),
                                slug: kDistanceContract.slug,
                                linkLabel: 'Mesafeli Hizmet Sözleşmesi\'ni',
                                tail: 'okudum, kabul ediyorum',
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _Row(
                          label: 'Toplam',
                          value: _tl(s.totalKurus),
                          strong: true),
                      Divider(height: 16, color: c.borderSubtle),
                      _Row(
                          label: 'Uzmana aktarılacak (%88)',
                          value: _tl(s.proPayoutKurus)),
                      _Row(
                          label: 'Ustanomi hizmet bedeli (%12)',
                          value: _tl(s.platformFeeKurus)),
                      const SizedBox(height: 8),
                      Text(
                        '${offer.estimatedDuration}'
                        '${offer.warrantyLabel.isNotEmpty ? ' · ${offer.warrantyLabel}' : ''} · '
                        'Teslimi onaylayana kadar ödeme bekler. Yanıt vermezsen teslim incelemeye alınır. İş başlamadan İşlerim üzerinden tam iadeyle iptal edebilirsin. Erken başlama için ayrı onayın gerekir.',
                        style: TextStyle(color: c.textMuted, fontSize: 12.5),
                      ),
                      const SizedBox(height: 8),
                      Text(warrantyDetails(offer.warrantyLabel),
                          style: TextStyle(color: c.textMuted, fontSize: 12.5)),
                      QuotePanel(offer: offer, checkout: true),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('checkout-confirm'),
                onPressed: consent.isComplete
                    ? () => Navigator.of(context).pop(consent)
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: Text('Onayla ve öde · ${_tl(s.totalKurus)}'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Vazgeç'),
              ),
            ],
          ),
        ),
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

class _SpecialOfferUnavailable extends StatelessWidget {
  const _SpecialOfferUnavailable({
    required this.title,
    required this.message,
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text('Özel teklif',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EmptyState(
                icon: Icons.lock_outline_rounded,
                title: title,
                message: message,
              ),
              if (onRetry != null) ...<Widget>[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: onRetry,
                  child: const Text('Tekrar dene'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
