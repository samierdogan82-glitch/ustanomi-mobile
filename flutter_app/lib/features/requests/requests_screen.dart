import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../pro_onboarding/kyc_status_card.dart';
import '../pro_onboarding/pro_application.dart';
import '../jobs/jobs_screen.dart';
import '../../core/ustanomi_domain.dart';
import 'lead_models.dart';
import 'lead_photo_strip.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';

/// The customer's requests, or in pro mode the open leads and assigned jobs.
/// Signed-out users see a prompt to verify by SMS.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool loggedIn =
        ref.watch(authControllerProvider.select((AuthState s) => s.isLoggedIn));
    final bool pro =
        ref.watch(authControllerProvider.select((AuthState s) => s.isPro));
    if (loggedIn && pro) return const _ProHome();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Taleplerim'),
        backgroundColor: context.colors.bgPrimary,
        actions: <Widget>[
          if (loggedIn)
            IconButton(
              tooltip: 'İşlerim',
              icon: const Icon(Icons.handshake_outlined),
              onPressed: () => context.push('/jobs'),
            ),
        ],
      ),
      floatingActionButton: loggedIn
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/requests/new'),
              backgroundColor: context.colors.accentAmber,
              foregroundColor: context.colors.onAccent,
              icon: const Icon(Icons.add),
              label: const Text('Yeni talep',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: loggedIn ? const _LeadList() : const _SignedOut(),
    );
  }
}

class _LeadList extends ConsumerWidget {
  const _LeadList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Lead>> leads = ref.watch(leadsProvider);
    return leads.when(
      loading: () => const SkeletonList(),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(userMessage(e),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
          TextButton(
              onPressed: ref.read(leadsProvider.notifier).refresh,
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (List<Lead> list) => RefreshIndicator(
        onRefresh: ref.read(leadsProvider.notifier).refresh,
        child: list.isEmpty
            ? ListView(children: const <Widget>[
                EmptyState(
                  icon: Icons.assignment_outlined,
                  title: 'Henüz talebiniz yok.',
                  message:
                      'Ne yaptırmak istediğini yaz; uzmanlar teklif versin, sen karşılaştırıp seç.',
                ),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int i) => EntranceAnimation(
                    index: i,
                    child: Pressable(
                        child: _LeadCard(lead: list[i], ownerActions: true))),
              ),
      ),
    );
  }
}

class _LeadCard extends ConsumerWidget {
  const _LeadCard({required this.lead, this.route, this.ownerActions = false});
  final Lead lead;

  /// Pro mode pushes the offer screen; customers open the offers list.
  final String? route;

  /// Customer list: show "Talebi iptal et" while the lead is open.
  final bool ownerActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool open = lead.isOpen;
    final StatusTone stateTone = open
        ? StatusTone.progress
        : (lead.isCancelled || lead.isExpired
            ? StatusTone.danger
            : StatusTone.success);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => route != null
            ? context.push(route!, extra: lead)
            : context.push('/requests/${lead.leadId}/offers',
                extra: lead.serviceTitle),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(children: <Widget>[
                  Expanded(
                    child: Text(lead.serviceTitle,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                  if (lead.isTargeted && route != null) ...<Widget>[
                    // Pro list: this lead was addressed to me alone.
                    _Badge(
                        label: 'Sana özel',
                        icon: Icons.assignment_ind_outlined,
                        color: context.colors.amberText),
                    const SizedBox(width: 6),
                  ],
                  StatusChip(lead.stateLabel,
                      tone: stateTone,
                      icon: open ? Icons.hourglass_top_rounded : null),
                ]),
                const SizedBox(height: 4),
                Text(lead.summary,
                    style: TextStyle(
                        color: context.colors.amberText, fontSize: 12)),
                if (lead.isTargeted && ownerActions) ...<Widget>[
                  // Customer list: the request went to one pro only.
                  const SizedBox(height: 6),
                  _Badge(
                      label: lead.targetLabel,
                      icon: Icons.assignment_ind_outlined,
                      color: context.colors.accentSecondary),
                ],
                if (lead.details.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(lead.details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.colors.textMuted)),
                ],
                if (lead.photos.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  LeadPhotoStrip(photos: lead.photos, size: 56),
                ],
                if (ownerActions) ...<Widget>[
                  const SizedBox(height: 12),
                  _LeadProgress(lead: lead),
                  const Divider(height: 20),
                  // Next step first; cancelling stays quieter on the left.
                  Row(children: <Widget>[
                    if (lead.canCancel)
                      Flexible(
                        child: TextButton.icon(
                          onPressed: () => _confirmCancel(context, ref, lead),
                          style: TextButton.styleFrom(
                              foregroundColor: context.colors.textMuted,
                              padding: EdgeInsets.zero),
                          icon: const Icon(Icons.close, size: 16),
                          label: const Text('Talebi iptal et',
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    const Spacer(),
                    Text(
                        maxLines: 1,
                        lead.offersCount == 0
                            ? (lead.isOpen ? 'Teklif bekleniyor' : '')
                            : '${lead.offersCount} teklif · Gör',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: lead.offersCount == 0
                                ? context.colors.textMuted
                                : context.colors.amberText)),
                    if (lead.offersCount > 0)
                      Icon(Icons.chevron_right_rounded,
                          color: context.colors.amberText),
                  ]),
                ],
              ]),
        ),
      ),
    );
  }
}

/// Where the request is: Talep → Teklifler → Ödeme → İş.
class _LeadProgress extends StatelessWidget {
  const _LeadProgress({required this.lead});
  final Lead lead;

  static const List<String> _steps = <String>[
    'Talep',
    'Teklifler',
    'Ödeme',
    'İş'
  ];

  int get _reached {
    if (lead.isCancelled || lead.isExpired) return 0;
    final String s = lead.effectiveState();
    if (s == 'OFFER_ACCEPTED' || s == 'ASSIGNED') return 3;
    return lead.offersCount > 0 ? 1 : 0;
  }

  @override
  Widget build(BuildContext context) {
    final int reached = _reached;
    final bool stopped = lead.isCancelled || lead.isExpired;
    return Semantics(
      label: 'Aşama: ${_steps[reached]}',
      child: Row(children: <Widget>[
        for (int i = 0; i < _steps.length; i++) ...<Widget>[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                // Level with the dots, not with the dot + label column.
                margin: const EdgeInsets.only(bottom: 18),
                color: !stopped && i <= reached
                    ? context.colors.accentAmber
                    : context.colors.borderSubtle,
              ),
            ),
          Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: !stopped && i <= reached
                    ? context.colors.accentAmber
                    : context.colors.bgElevated,
                border: Border.all(
                    color: !stopped && i <= reached
                        ? context.colors.accentAmber
                        : context.colors.borderSubtle),
              ),
            ),
            const SizedBox(height: 4),
            Text(_steps[i],
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight:
                        i == reached ? FontWeight.w800 : FontWeight.w500,
                    color: !stopped && i <= reached
                        ? context.colors.textPrimary
                        : context.colors.textMuted)),
          ]),
        ],
      ]),
    );
  }
}

/// Small rounded tag: "Sana özel" on the pro side, "Doğrudan: @handle" for
/// the customer.
class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.icon, required this.color});
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: color)),
        ]),
      );
}

/// Asks on the root navigator (the floating menu must not cover it), then
/// cancels and reports the server's answer in a snackbar.
Future<void> _confirmCancel(
    BuildContext context, WidgetRef ref, Lead lead) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final bool? ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('Talebi iptal et'),
      content: Text(
          '"${lead.serviceTitle}" talebi kapanacak; gelen teklifler reddedilecek '
          've uzmanlar bilgilendirilecek. Bu işlem geri alınamaz.'),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
              backgroundColor: context.colors.accentCoral),
          child: const Text('İptal et'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await ref.read(leadsProvider.notifier).cancel(lead.leadId);
    messenger
        ?.showSnackBar(const SnackBar(content: Text('Talep iptal edildi.')));
  } on ApiException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// Pro mode: "İş fırsatları" to bid on, "Tekliflerim" made so far, "İşlerim"
/// assigned to this pro, and "Taleplerim": the requests this pro opened as a
/// customer, each opening the offers it received.
class _ProHome extends ConsumerWidget {
  const _ProHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Lead>> leads = ref.watch(proLeadsProvider);
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Uzman paneli'),
          backgroundColor: context.colors.bgPrimary,
          bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: <Widget>[
                Tab(text: 'İş fırsatları'),
                Tab(text: 'Tekliflerim'),
                Tab(text: 'İşlerim'),
                Tab(text: 'Taleplerim'),
              ]),
        ),
        body: TabBarView(children: <Widget>[
          leads.when(
            loading: () => const SkeletonList(),
            error: (Object e, _) => e is ApiException &&
                    e.errorCode == kErrorProVerificationRequired
                ? const _VerificationNeeded()
                : Center(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(userMessage(e),
                              textAlign: TextAlign.center,
                              style:
                                  TextStyle(color: context.colors.textMuted)),
                          TextButton(
                              onPressed:
                                  ref.read(proLeadsProvider.notifier).refresh,
                              child: const Text('Tekrar dene')),
                        ]),
                  ),
            data: (List<Lead> list) => _ProLeadList(
              leads: list.where((Lead l) => l.isOpen).toList(growable: false),
              empty: 'Şu an açık talep yok.',
            ),
          ),
          const _MyOffersList(),
          const JobsList(),
          const _OwnLeads(),
        ]),
      ),
    );
  }
}

/// "Taleplerim" for a pro: the same list a customer sees (offers received,
/// cancel while open) with its own "Yeni talep" button.
class _OwnLeads extends StatelessWidget {
  const _OwnLeads();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'pro-new-request',
        onPressed: () => context.push('/requests/new'),
        backgroundColor: context.colors.accentAmber,
        foregroundColor: context.colors.onAccent,
        icon: const Icon(Icons.add),
        label: const Text('Yeni talep',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: const _LeadList(),
    );
  }
}

/// "Tekliflerim": every offer with the lead it was made on; a pending one can
/// be taken back here, the row opens the lead.
class _MyOffersList extends ConsumerWidget {
  const _MyOffersList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Offer>> offers = ref.watch(myAllOffersProvider);
    return offers.when(
      loading: () => const SkeletonList(),
      error: (Object e, _) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(userMessage(e),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
          TextButton(
              onPressed: () => ref.invalidate(myAllOffersProvider),
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (List<Offer> list) => RefreshIndicator(
        onRefresh: () => ref.refresh(myAllOffersProvider.future),
        child: list.isEmpty
            ? ListView(children: const <Widget>[
                EmptyState(
                  icon: Icons.local_offer_outlined,
                  title: 'Henüz teklif vermedin.',
                  message:
                      'İş fırsatları sekmesinden bir talep seç ve fiyatını yaz.',
                ),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int i) {
                  final Offer o = list[i];
                  final bool live = o.isOpen;
                  return EntranceAnimation(
                    index: i,
                    child: Card(
                      child: ListTile(
                        onTap: () =>
                            context.push('/requests/${o.leadId}/offer'),
                        title: Text(o.leadTitle ?? 'Talep #${o.leadId}',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${UstanomiDomain.formatMoneyFromKurus(o.priceKurus)} · ${o.estimatedDuration}'),
                        trailing: Text(
                            live
                                ? (o.awaitingDecision
                                    ? 'Onay bekliyor'
                                    : o.quote?.expired == true
                                        ? 'Süresi doldu'
                                        : o.stateLabel)
                                : (o.isPending && o.leadState != null
                                    ? 'Talep kapandı'
                                    : o.stateLabel),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: o.isAccepted
                                    ? context.colors.accentSecondary
                                    : context.colors.textMuted)),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _ProLeadList extends ConsumerWidget {
  const _ProLeadList({required this.leads, required this.empty});
  final List<Lead> leads;
  final String empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: ref.read(proLeadsProvider.notifier).refresh,
      child: leads.isEmpty
          ? ListView(children: <Widget>[
              EmptyState(
                icon: Icons.inbox_outlined,
                title: empty,
                message:
                    'Yeni talepler geldiğinde burada görünür; aşağı çekip yenileyebilirsin.',
              ),
            ])
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: leads.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (BuildContext context, int i) => EntranceAnimation(
                  index: i,
                  child: Pressable(
                      child: _LeadCard(
                          lead: leads[i],
                          route: '/requests/${leads[i].leadId}/offer'))),
            ),
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Icon(Icons.assignment_outlined,
              size: 56, color: context.colors.textMuted),
          const SizedBox(height: 12),
          Text('Taleplerinizi görmek için telefonunuzu doğrulayın.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: () => context.push('/login'),
              child: const Text('Giriş yap')),
        ]),
      ),
    );
  }
}

/// api/leads.php answers 403 with this code to a pro whose identity is not
/// verified yet: the open leads tab explains why and where to go.
const String kErrorProVerificationRequired = 'PRO_VERIFICATION_REQUIRED';

class _VerificationNeeded extends ConsumerWidget {
  const _VerificationNeeded();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthUser? user = ref.watch(authControllerProvider).user;
    final bool pending = user?.kycStatus == KycStatus.pending;
    return ListView(children: <Widget>[
      if (user != null) KycStatusCard(user: user),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          pending
              ? 'Açık talepleri doğrulama onaylanınca görürsün. Teklifler ve işler sekmeleri açık.'
              : 'Açık talepleri görmek ve teklif vermek için kimlik ve belge doğrulaması gerekiyor.',
          style: TextStyle(color: context.colors.textMuted),
        ),
      ),
      if (!pending)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FilledButton.icon(
            key: const Key('kyc-apply'),
            onPressed: () => context.push('/become-pro'),
            icon: const Icon(Icons.badge_outlined),
            label: const Text('Doğrulamaya başvur'),
          ),
        ),
    ]);
  }
}
