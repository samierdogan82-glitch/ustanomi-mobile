import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';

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

  Future<void> _confirmAndAccept(Offer offer) async {
    final bool? ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: UstanomiTokens.bgSurface,
      builder: (BuildContext context) => _AcceptSheet(offer: offer),
    );
    if (ok != true || !mounted) return;

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final CheckoutResult r =
          await ref.read(offersRepositoryProvider).accept(offer);
      HapticFeedback.mediumImpact();
      ref.invalidate(offersProvider(widget.leadId));
      ref.read(leadsProvider.notifier).markOfferAccepted(widget.leadId);
      messenger.showSnackBar(SnackBar(
        content: Text(
            '${_tl(r.totalKurus)} güvenli havuza alındı. Usta işi bitirince onaylayın.'),
        action: SnackBarAction(
            label: 'İşlerim',
            onPressed: () {
              if (mounted) context.push('/jobs');
            }),
      ));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(
          content: Text(e.message),
          backgroundColor: UstanomiTokens.accentCoral));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Offer>> offers =
        ref.watch(offersProvider(widget.leadId));
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: UstanomiTokens.bgPrimary,
        title: Text(widget.leadTitle ?? 'Teklifler',
            overflow: TextOverflow.ellipsis),
      ),
      body: offers.when(
        loading: () => const SkeletonList(),
        error: (Object e, _) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Text('$e',
                textAlign: TextAlign.center,
                style: const TextStyle(color: UstanomiTokens.textMuted)),
            TextButton(
              onPressed: () => ref.invalidate(offersProvider(widget.leadId)),
              child: const Text('Tekrar dene'),
            ),
          ]),
        ),
        data: (List<Offer> list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                    'Henüz teklif yok. Ustalar talebinizi görünce burada listelenecek.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: UstanomiTokens.textMuted)),
              ),
            );
          }
          final List<Offer> sorted = sortOffers(list, _sort);
          final int cheapest = list
              .map((Offer o) => o.priceKurus)
              .reduce((int a, int b) => a < b ? a : b);
          final bool anyAccepted = list.any((Offer o) => o.isAccepted);
          return RefreshIndicator(
            onRefresh: () => ref.refresh(offersProvider(widget.leadId).future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: <Widget>[
                Row(children: <Widget>[
                  Text('${list.length} teklif',
                      style: const TextStyle(color: UstanomiTokens.textMuted)),
                  const Spacer(),
                  SegmentedButton<OfferSort>(
                    segments: const <ButtonSegment<OfferSort>>[
                      ButtonSegment<OfferSort>(
                          value: OfferSort.price, label: Text('Fiyat')),
                      ButtonSegment<OfferSort>(
                          value: OfferSort.warranty, label: Text('Garanti')),
                    ],
                    selected: <OfferSort>{_sort},
                    showSelectedIcon: false,
                    onSelectionChanged: (Set<OfferSort> s) =>
                        setState(() => _sort = s.first),
                  ),
                ]),
                const SizedBox(height: 12),
                for (final Offer o in sorted) ...<Widget>[
                  EntranceAnimation(
                      index: sorted.indexOf(o),
                      child: _OfferCard(
                        offer: o,
                        isCheapest: o.priceKurus == cheapest && list.length > 1,
                        canAccept: !anyAccepted,
                        onAccept: () => _confirmAndAccept(o),
                      )),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.isCheapest,
    required this.canAccept,
    required this.onAccept,
  });

  final Offer offer;
  final bool isCheapest;
  final bool canAccept;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final Color border = offer.isAccepted
        ? UstanomiTokens.accentSecondary
        : (isCheapest
            ? UstanomiTokens.accentAmber
            : UstanomiTokens.borderSubtle);
    return Container(
      decoration: BoxDecoration(
        color: UstanomiTokens.bgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: border, width: offer.isAccepted || isCheapest ? 1.5 : 1),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              const CircleAvatar(
                radius: 18,
                backgroundColor: UstanomiTokens.bgElevated,
                child: Icon(Icons.engineering,
                    size: 20, color: UstanomiTokens.accentAmber),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(offer.proDisplayName,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              if (offer.isAccepted)
                const _Badge(
                    text: 'Kabul edildi', color: UstanomiTokens.accentSecondary)
              else if (isCheapest)
                const _Badge(
                    text: 'En uygun', color: UstanomiTokens.accentAmber),
            ]),
            const SizedBox(height: 10),
            Text(_tl(offer.priceKurus),
                style: UstanomiTokens.tabularMono.copyWith(fontSize: 22)),
            const SizedBox(height: 8),
            Wrap(spacing: 14, runSpacing: 4, children: <Widget>[
              _Meta(icon: Icons.schedule, text: offer.estimatedDuration),
              if (offer.warrantyLabel.isNotEmpty)
                _Meta(
                    icon: Icons.verified_user_outlined,
                    text: offer.warrantyLabel),
            ]),
            if (offer.proposalNote.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(offer.proposalNote,
                  style: const TextStyle(color: UstanomiTokens.textMuted)),
            ],
            if (canAccept) ...<Widget>[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onAccept,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: UstanomiTokens.accentAmber,
                  foregroundColor: UstanomiTokens.bgPrimary,
                  textStyle: const TextStyle(fontWeight: FontWeight.w800),
                ),
                child: const Text('Teklifi kabul et'),
              ),
            ],
          ]),
    );
  }
}

/// Shows exactly where the money goes before the customer commits.
class _AcceptSheet extends StatelessWidget {
  const _AcceptSheet({required this.offer});
  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final EscrowSplitResult s =
        UstanomiDomain.calculateEscrowSplitKurus(offer.priceKurus);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('${offer.proDisplayName} teklifini kabul et',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              _Row(label: 'Toplam', value: _tl(s.totalKurus), strong: true),
              _Row(label: 'Ustaya aktarılacak', value: _tl(s.proPayoutKurus)),
              _Row(
                  label: 'Ustanomi hizmet bedeli',
                  value: _tl(s.platformFeeKurus)),
              const SizedBox(height: 12),
              const Text(
                'Ödeme güvenli havuzda tutulur; iş bitip onaylayana kadar ustaya geçmez.',
                style: TextStyle(color: UstanomiTokens.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: UstanomiTokens.accentAmber,
                  foregroundColor: UstanomiTokens.bgPrimary,
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: Text('${_tl(s.totalKurus)} ile onayla'),
              ),
              TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Vazgeç')),
            ]),
      ),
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
                        ? UstanomiTokens.textPrimary
                        : UstanomiTokens.textMuted)),
          ),
          const SizedBox(width: 12),
          Text(value,
              style: UstanomiTokens.tabularMono
                  .copyWith(fontSize: strong ? 18 : 14)),
        ]),
      );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(20)),
        child: Text(text,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w800, color: color)),
      );
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(icon, size: 15, color: UstanomiTokens.textMuted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, color: UstanomiTokens.textMuted)),
        ),
      ]);
}
