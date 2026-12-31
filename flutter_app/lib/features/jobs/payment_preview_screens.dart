import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ustanomi_domain.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../messages/inbox_screen.dart' show kInboxPath;
import '../requests/offer_models.dart';
import '../requests/offers_screen.dart' show showCheckoutConsentSheet;
import 'job_models.dart';
import 'jobs_screen.dart';

/// Explicit outcome for local synthetic payment preview flows (`065`–`067`).
/// Never wired into live PayTR checkout or webhook settlement.
enum PaymentPreviewOutcome { pending, confirmedPaid, failed }

class PaymentPreviewArgs {
  const PaymentPreviewArgs({
    required this.txRef,
    required this.offer,
    this.outcome = PaymentPreviewOutcome.pending,
    this.confirmedJob,
  });

  final String txRef;
  final Offer offer;
  final PaymentPreviewOutcome outcome;
  final EscrowJob? confirmedJob;
}

String _formatAmount(int kurus) {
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

PaymentPreviewArgs _resolvePreviewArgs(
  WidgetRef ref,
  PaymentPreviewArgs? explicit,
) {
  if (explicit != null) return explicit;
  final bool localSample = ref.watch(localSampleMediaProvider);
  if (!localSample) {
    return const PaymentPreviewArgs(
      txRef: '',
      offer: Offer(
        offerId: 0,
        leadId: 0,
        subMerchantId: '',
        proDisplayName: '',
        category: '',
        priceKurus: 0,
        estimatedDuration: '',
        warrantyLabel: '',
        proposalNote: '',
        state: 'PENDING',
      ),
      outcome: PaymentPreviewOutcome.pending,
    );
  }
  return const PaymentPreviewArgs(
    txRef: 'US-2048',
    outcome: PaymentPreviewOutcome.pending,
    offer: Offer(
      offerId: 501,
      leadId: 1,
      proUserId: 101,
      subMerchantId: 'demo_sm_emre',
      proDisplayName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
      category: 'Mobilya Montaj',
      priceKurus: 250000,
      estimatedDuration: 'Yarın · 10.00',
      warrantyLabel: 'Ek garanti yok',
      proposalNote: 'Dolap montajı',
      state: 'PENDING',
      leadTitle: 'Dolap montajı',
      leadState: 'OPEN_FOR_OFFERS',
      proVerified: true,
    ),
    confirmedJob: EscrowJob(
      id: 2048,
      requestCode: 'US-2048',
      customerId: 1,
      masterId: 101,
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Dolap montajı',
      description: 'Üç kapak montajı.',
      amountKurus: 250000,
      escrowStatus: 'FUNDS_HELD_IN_POOL',
      paymentReference: 'US-2048',
      proName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
    ),
  );
}

Widget? _previewNavBar(BuildContext context) {
  final GoRouter? router = GoRouter.maybeOf(context);
  if (router == null) return null;
  return FloatingNavBar(
    items: const <FloatingNavItem>[
      FloatingNavItem(
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
          label: 'Ana Sayfa'),
      FloatingNavItem(
          icon: Icons.search, selectedIcon: Icons.search, label: 'Keşfet'),
      FloatingNavItem(
          icon: Icons.chat_bubble_outline_rounded,
          selectedIcon: Icons.chat_bubble_rounded,
          label: 'Gelen kutusu'),
      FloatingNavItem(
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          label: 'Profil'),
    ],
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
  );
}

/// 065: Banka doğrulaması — synthetic local transition preview without password input or payment execution.
class BankPreview065Screen extends ConsumerWidget {
  const BankPreview065Screen({super.key, this.args});

  final PaymentPreviewArgs? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final PaymentPreviewArgs data = _resolvePreviewArgs(ref, args);
    final bool hasOffer = data.offer.offerId > 0;
    final GoRouter? router = GoRouter.maybeOf(context);

    void openChecking() {
      if (router != null) {
        router.push('/jobs/preview/checking', extra: data);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PaymentChecking066Screen(args: data),
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Banka doğrulaması',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Temsili banka geçişi. Bu belge şifre istemez ve para çekmez.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _previewNavBar(context),
      body: !hasOffer
          ? const Center(
              child: EmptyState(
                icon: Icons.lock_outline_rounded,
                title: 'Önizleme verisi bulunamadı.',
                message:
                    'Geçerli bir teklif seçilmeden ödeme önizlemesi açılmaz.',
              ),
            )
          : Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: c.cta.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            color: c.amberText,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Kart bilgileri yalnız ödeme kuruluşunun ekranında girilir.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: c.textMuted,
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
                        child: Column(
                          children: <Widget>[
                            ListTile(
                              leading: Icon(Icons.lock_outline_rounded,
                                  color: c.textMuted),
                              title: const Text(
                                '3D Secure',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                'Banka onayı bekleniyor',
                                style:
                                    TextStyle(color: c.textMuted, fontSize: 13),
                              ),
                            ),
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: c.borderSubtle),
                            ListTile(
                              leading: Icon(Icons.credit_card_outlined,
                                  color: c.textMuted),
                              title: const Text(
                                'İşlem tutarı',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                _formatAmount(data.offer.priceKurus),
                                key: const Key('bank-preview-amount'),
                                style:
                                    TextStyle(color: c.textMuted, fontSize: 13),
                              ),
                            ),
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: c.borderSubtle),
                            ListTile(
                              key: const Key('bank-preview-cancel-row'),
                              leading: Icon(Icons.arrow_back_rounded,
                                  color: c.textMuted),
                              title: const Text(
                                'İşlemden vazgeç',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Temsili banka geçişi. Bu belge şifre istemez ve para çekmez.',
                        key: const Key('bank-preview-compliance-note'),
                        style: TextStyle(color: c.textMuted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('bank-preview-next-cta'),
                      onPressed: openChecking,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      child: const Text('Örnek sonucu gör'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// 066: Ödeme kontrol ediliyor — client return screen never counts as payment confirmation.
class PaymentChecking066Screen extends ConsumerStatefulWidget {
  const PaymentChecking066Screen({super.key, this.args});

  final PaymentPreviewArgs? args;

  @override
  ConsumerState<PaymentChecking066Screen> createState() =>
      _PaymentChecking066ScreenState();
}

class _PaymentChecking066ScreenState
    extends ConsumerState<PaymentChecking066Screen> {
  String? _statusNotice;

  void _checkStatus(PaymentPreviewArgs data) {
    final GoRouter? router = GoRouter.maybeOf(context);
    switch (data.outcome) {
      case PaymentPreviewOutcome.pending:
        setState(() {
          _statusNotice =
              'Ödeme henüz doğrulanmadı; dönüş ekranı tek başına onay sayılmaz.';
        });
      case PaymentPreviewOutcome.failed:
        if (router != null) {
          router.push('/jobs/preview/failed', extra: data);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PaymentFailed067Screen(args: data),
            ),
          );
        }
      case PaymentPreviewOutcome.confirmedPaid:
        final EscrowJob confirmed = data.confirmedJob ??
            EscrowJob(
              id: data.offer.leadId > 0 ? data.offer.leadId : 2048,
              requestCode: data.txRef,
              customerId: 1,
              masterId: data.offer.proUserId,
              category: data.offer.category,
              city: 'Konya',
              district: 'Selçuklu',
              title: data.offer.leadTitle ?? data.offer.proposalNote,
              description: data.offer.proposalNote,
              amountKurus: data.offer.priceKurus,
              escrowStatus: 'FUNDS_HELD_IN_POOL',
              paymentReference: data.txRef,
              proName: data.offer.proDisplayName,
              proHandle: data.offer.proHandle,
            );
        if (router != null) {
          router.push('/jobs/${confirmed.id}?preview=1', extra: confirmed);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => JobTracking068Screen(
                jobId: confirmed.id,
                initialJob: confirmed,
                isSyntheticPreview: true,
              ),
            ),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final PaymentPreviewArgs data = _resolvePreviewArgs(ref, widget.args);
    final bool hasOffer = data.offer.offerId > 0;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Ödeme kontrol ediliyor',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Uygulamanın dönüş ekranı tek başına ödeme onayı sayılmaz.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _previewNavBar(context),
      body: !hasOffer
          ? const Center(
              child: EmptyState(
                icon: Icons.access_time_rounded,
                title: 'Önizleme verisi bulunamadı.',
                message: 'Geçerli bir işlem kaydı seçilmedi.',
              ),
            )
          : Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: c.cta.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.access_time_rounded,
                            color: c.amberText,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Bankadan sonucu bekliyoruz. Yeniden ödeme yapma.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: c.textMuted,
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
                        child: Column(
                          children: <Widget>[
                            ListTile(
                              leading: Icon(Icons.description_outlined,
                                  color: c.textMuted),
                              title: const Text(
                                'İşlem kaydı',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                data.txRef,
                                key: const Key('checking-tx-ref'),
                                style:
                                    TextStyle(color: c.textMuted, fontSize: 13),
                              ),
                            ),
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: c.borderSubtle),
                            ListTile(
                              leading: Icon(Icons.credit_card_outlined,
                                  color: c.textMuted),
                              title: const Text(
                                'Bekleyen tutar',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                _formatAmount(data.offer.priceKurus),
                                key: const Key('checking-amount'),
                                style:
                                    TextStyle(color: c.textMuted, fontSize: 13),
                              ),
                            ),
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: c.borderSubtle),
                            ListTile(
                              key: const Key('checking-support-row'),
                              leading: Icon(Icons.chat_bubble_outline_rounded,
                                  color: c.textMuted),
                              title: const Text(
                                'Destek al',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                              onTap: () => ScaffoldMessenger.maybeOf(context)
                                  ?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'İşlem ${data.txRef} banka onayı bekliyor. Ödeme tamamlanmadan yeni çekim yapmayın.',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Uygulamanın dönüş ekranı tek başına ödeme onayı sayılmaz.',
                        key: const Key('payment-return-not-approval-note'),
                        style: TextStyle(color: c.textMuted, fontSize: 12.5),
                      ),
                      if (_statusNotice != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Container(
                          key: const Key('checking-pending-warning'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.bgElevated,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _statusNotice!,
                            style: TextStyle(
                              color: c.amberText,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('checking-view-status-cta'),
                      onPressed: () => _checkStatus(data),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      child: const Text('Durumu gör'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// 067: Ödeme tamamlanmadı — allows retry (`→ 053`) ONLY on definitive failure while preserving selected offer.
class PaymentFailed067Screen extends ConsumerWidget {
  const PaymentFailed067Screen({
    super.key,
    this.args,
    this.onRetryCheckout,
  });

  final PaymentPreviewArgs? args;
  final ValueChanged<Offer>? onRetryCheckout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final PaymentPreviewArgs data = _resolvePreviewArgs(
      ref,
      args,
    );
    final bool localSample = ref.watch(localSampleMediaProvider);
    final PaymentPreviewOutcome effectiveOutcome = args == null && localSample
        ? PaymentPreviewOutcome.failed
        : data.outcome;
    final bool hasOffer = data.offer.offerId > 0;
    final bool canRetry =
        hasOffer && effectiveOutcome == PaymentPreviewOutcome.failed;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Ödeme tamamlanmadı',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Yeni ödeme ancak önceki denemenin sonucu belirliyse açılır.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _previewNavBar(context),
      body: !hasOffer
          ? const Center(
              child: EmptyState(
                icon: Icons.info_outline_rounded,
                title: 'Önizleme verisi bulunamadı.',
                message: 'Başarısız deneme için seçili teklif bulunamadı.',
              ),
            )
          : Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: c.accentCoral.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.info_outline_rounded,
                            color: c.accentCoral,
                            size: 34,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Banka işlemi reddetti. Ödenmiş iş oluşturulmadı.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: c.textMuted,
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
                        child: Column(
                          children: <Widget>[
                            ListTile(
                              leading: Icon(Icons.credit_card_outlined,
                                  color: c.textMuted),
                              title: const Text(
                                'Başarısız işlem',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                _formatAmount(data.offer.priceKurus),
                                key: const Key('failed-preview-amount'),
                                style:
                                    TextStyle(color: c.textMuted, fontSize: 13),
                              ),
                              trailing: data.offer.proDisplayName.isEmpty
                                  ? null
                                  : Text(
                                      data.offer.proDisplayName,
                                      style: TextStyle(
                                          color: c.textMuted, fontSize: 12),
                                    ),
                            ),
                            Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                                color: c.borderSubtle),
                            ListTile(
                              key: const Key('failed-inspect-offers-row'),
                              leading: Icon(Icons.arrow_back_rounded,
                                  color: c.textMuted),
                              title: const Text(
                                'Teklifleri incele',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                              onTap: () {
                                final GoRouter? router =
                                    GoRouter.maybeOf(context);
                                if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                } else if (router != null &&
                                    data.offer.leadId > 0) {
                                  router.go(
                                      '/requests/${data.offer.leadId}/offers');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        canRetry
                            ? 'Yeni ödeme ancak önceki denemenin sonucu belirliyse açılır.'
                            : 'Önceki denemenin kesin sonucu alınmadan yeni ödeme açılamaz.',
                        key: const Key('failed-definitive-guard-note'),
                        style: TextStyle(
                          color: canRetry ? c.textMuted : c.accentCoral,
                          fontSize: 12.5,
                          fontWeight:
                              canRetry ? FontWeight.w400 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('failed-retry-checkout-cta'),
                      onPressed: canRetry
                          ? () {
                              if (onRetryCheckout != null) {
                                onRetryCheckout!(data.offer);
                              } else {
                                showCheckoutConsentSheet(context, data.offer);
                              }
                            }
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      child: const Text('Tekrar dene'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
