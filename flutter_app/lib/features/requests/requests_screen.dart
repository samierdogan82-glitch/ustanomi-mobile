import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../jobs/job_models.dart';
import '../jobs/jobs_repository.dart';
import '../jobs/jobs_screen.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../pro_onboarding/kyc_status_card.dart';
import '../pro_onboarding/pro_application.dart';
import 'lead_models.dart';
import 'lead_photo_strip.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';

/// Enforces `060` rule: paid / escrow-backed leads cannot go through simple lead cancellation.
bool isLeadProtectedByPaidJob(
  Lead lead, {
  List<EscrowJob>? jobs,
  int? customerId,
}) {
  if (!lead.canCancel ||
      (lead.assignedJobId != null && lead.assignedJobId!.isNotEmpty) ||
      lead.state == 'OFFER_ACCEPTED') {
    return true;
  }
  if (jobs == null || customerId == null) return false;
  for (final EscrowJob job in jobs) {
    if (job.customerId == customerId &&
        job.escrowStatus != 'REFUNDED' &&
        job.escrowStatus != 'PAYMENT_FAILED' &&
        (job.requestCode == 'JOB-${lead.leadId}' ||
            (lead.assignedJobId != null &&
                lead.assignedJobId!.isNotEmpty &&
                job.requestCode == lead.assignedJobId))) {
      return true;
    }
  }
  return false;
}

/// Enforces `055` visibility rules regardless of repository source:
/// only open, valid leads not owned by [viewerProUserId], keeping private
/// targeted leads strictly scoped to their addressed pro.
List<Lead> filterValidProOpportunities(
  List<Lead> list, {
  int? viewerProUserId,
}) =>
    list.where((Lead l) {
      if (!l.isOpen) return false;
      if (viewerProUserId != null && l.ownerCustomerId == viewerProUserId) {
        return false;
      }
      if (l.isTargeted) {
        return viewerProUserId != null && l.targetProUserId == viewerProUserId;
      }
      return true;
    }).toList(growable: false);

/// 054 (Customer "Taleplerim") or 055–058 (Pro "Usta paneli").
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool loggedIn =
        ref.watch(authControllerProvider.select((AuthState s) => s.isLoggedIn));
    final bool pro =
        ref.watch(authControllerProvider.select((AuthState s) => s.isPro));
    if (loggedIn && pro) return _ProHome(initialTab: initialTab);
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('Taleplerim',
            style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: c.bgPrimary,
        actions: <Widget>[
          if (loggedIn)
            IconButton(
              key: const Key('requests-add-icon'),
              tooltip: 'Yeni talep',
              icon: const Icon(Icons.add),
              onPressed: () => context.push('/requests/new'),
            ),
        ],
      ),
      body: loggedIn ? const _CustomerRequestsBody() : const _SignedOut(),
    );
  }
}

class _CustomerRequestsBody extends ConsumerWidget {
  const _CustomerRequestsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final AsyncValue<List<Lead>> leads = ref.watch(leadsProvider);

    return Column(
      children: <Widget>[
        Expanded(
          child: leads.when(
            loading: () => const SkeletonList(),
            error: (Object e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(userMessage(e),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textMuted)),
                  TextButton(
                      onPressed: ref.read(leadsProvider.notifier).refresh,
                      child: const Text('Tekrar dene')),
                ],
              ),
            ),
            data: (List<Lead> raw) {
              final bool useDemoRows = localSample &&
                  ref.watch(leadsRepositoryProvider) is DemoLeadsRepository;
              final List<Lead> displayLeads =
                  useDemoRows ? _demoCustomer054Leads(raw) : raw;
              final List<Lead> openLeads = displayLeads
                  .where((Lead l) => l.isOpen)
                  .toList(growable: false);
              final List<Lead> closedLeads = displayLeads
                  .where((Lead l) => l.isCancelled || l.isExpired)
                  .toList(growable: false);
              final int? myId = ref.watch(
                  authControllerProvider.select((AuthState s) => s.user?.id));
              final List<EscrowJob>? jobs = ref.watch(jobsProvider).value;
              final Lead? cancellableLead = openLeads
                  .where((Lead l) => !isLeadProtectedByPaidJob(l,
                      jobs: jobs, customerId: myId))
                  .firstOrNull;

              return RefreshIndicator(
                onRefresh: ref.read(leadsProvider.notifier).refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: <Widget>[
                    Text(
                      'Hizmet alan hesabım',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (displayLeads.isEmpty)
                      const EmptyState(
                        icon: Icons.assignment_outlined,
                        title: 'Henüz talebiniz yok.',
                        message:
                            'Ne yaptırmak istediğini yaz; uzmanlar teklif versin, sen karşılaştırıp seç.',
                      )
                    else
                      Material(
                        color: c.bgSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(color: c.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: <Widget>[
                            for (int i = 0;
                                i < openLeads.length;
                                i++) ...<Widget>[
                              if (i > 0) _rowDivider(c),
                              _CustomerLeadRow(
                                lead: openLeads[i],
                                sampleIndex: useDemoRows ? i : null,
                                onTap: () => context.push(
                                  '/requests/${openLeads[i].leadId}/offers',
                                  extra: openLeads[i],
                                ),
                              ),
                            ],
                            for (final Lead closed in closedLeads) ...<Widget>[
                              if (openLeads.isNotEmpty ||
                                  closedLeads.first != closed)
                                _rowDivider(c),
                              _CustomerLeadRow(
                                lead: closed,
                                sampleIndex: null,
                                onTap: null,
                              ),
                            ],
                            if (openLeads.isNotEmpty || closedLeads.isNotEmpty)
                              _rowDivider(c),
                            ListTile(
                              key: const Key('customer-expired-leads-row'),
                              leading: Icon(Icons.access_time_rounded,
                                  color: c.textMuted),
                              title: Text(
                                closedLeads.isEmpty
                                    ? 'Süresi dolan talepler'
                                    : 'Süresi dolan talepler (${closedLeads.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                              onTap: () =>
                                  _showClosedLeadsSheet(context, closedLeads),
                            ),
                            if (cancellableLead != null) ...<Widget>[
                              _rowDivider(c),
                              ListTile(
                                key: const Key('customer-cancel-active-row'),
                                leading: Icon(Icons.close_rounded,
                                    color: c.accentCoral),
                                title: Text(
                                  'Aktif talebi iptal et',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: c.accentCoral,
                                  ),
                                ),
                                trailing: Icon(Icons.chevron_right_rounded,
                                    color: c.textMuted),
                                onTap: () => confirmCancelLeadFlow(
                                    context, ref, cancellableLead),
                              ),
                            ],
                            _rowDivider(c),
                            ListTile(
                              key: const Key('customer-switch-pro-row'),
                              leading: Icon(Icons.build_outlined,
                                  color: c.textMuted),
                              title: const Text(
                                'Usta paneline geç',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.chevron_right_rounded,
                                  color: c.textMuted),
                              onTap: () => context.push('/become-pro'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        _BottomPrimaryCta(
          buttonKey: const Key('customer-new-request-cta'),
          label: 'Yeni talep oluştur',
          onPressed: () => context.push('/requests/new'),
        ),
      ],
    );
  }
}

class _CustomerLeadRow extends StatelessWidget {
  const _CustomerLeadRow({
    required this.lead,
    required this.sampleIndex,
    required this.onTap,
  });

  final Lead lead;
  final int? sampleIndex;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final String? thumb = lead.photos.isNotEmpty
        ? lead.photos.first
        : (sampleIndex == 0
            ? 'assets/brand/ustanomi_sample_dolap.png'
            : (sampleIndex == 1
                ? 'assets/brand/ustanomi_hero_marangoz.png'
                : null));
    final String area = lead.district.isNotEmpty ? lead.district : lead.city;
    final List<String> subParts = <String>[
      if (lead.isCancelled || lead.isExpired)
        lead.stateLabel
      else if (lead.offersCount > 0)
        '${lead.offersCount} yeni teklif${area.isNotEmpty ? ' · $area' : ''}'
      else if (lead.isOpen)
        'Teklif bekleniyor',
    ];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      onTap: onTap,
      leading: _LeadThumb(
        photoUrl: thumb,
        photosForStrip: lead.photos,
      ),
      title: Text(
        lead.serviceTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
      ),
      subtitle: (subParts.isEmpty && !lead.isTargeted)
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (subParts.isNotEmpty)
                  Text(
                    subParts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                if (lead.isTargeted)
                  Text(
                    lead.targetLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.accentAmber,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
      trailing: (lead.offersCount > 0 && lead.isOpen)
          ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
          : null,
    );
  }
}

Future<void> _showClosedLeadsSheet(
    BuildContext context, List<Lead> closedLeads) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgSurface,
    builder: (BuildContext ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Süresi dolan ve kapanan talepler',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (closedLeads.isEmpty)
              Text('Kapanmış veya süresi dolmuş talebiniz yok.',
                  style: TextStyle(color: ctx.colors.textMuted))
            else
              for (final Lead l in closedLeads)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.serviceTitle,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(l.stateLabel),
                ),
          ],
        ),
      ),
    ),
  );
}

List<Lead> _demoCustomer054Leads(List<Lead> existing) {
  final List<Lead> extra =
      existing.where((Lead l) => l.leadId != 1).toList(growable: false);
  return <Lead>[
    ...extra,
    const Lead(
      leadId: 1,
      serviceTitle: 'Dolap montajı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Üç dolap kapağı takılacak.',
      urgency: 'Acil',
      state: 'OPEN_FOR_OFFERS',
      offersCount: 2,
      photos: <String>['assets/brand/ustanomi_sample_dolap.png'],
    ),
    const Lead(
      leadId: 54,
      serviceTitle: 'Su arıtma bakımı',
      category: 'Tesisat',
      city: 'Konya',
      district: 'Meram',
      details: 'Filtre değişimi.',
      urgency: 'Bu Hafta İçinde',
      state: 'OPEN_FOR_OFFERS',
      offersCount: 0,
      photos: <String>['assets/brand/ustanomi_hero_marangoz.png'],
    ),
  ];
}

Future<void> confirmCancelLeadFlow(
    BuildContext context, WidgetRef ref, Lead lead) async {
  final UstanomiColors c = context.colors;
  final int? myId = ref.read(authControllerProvider).user?.id;
  final List<EscrowJob>? jobs = ref.read(jobsProvider).value;
  if (isLeadProtectedByPaidJob(lead, jobs: jobs, customerId: myId)) {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Ödemeli iş için ayrı iptal gerekir'),
        content: const Text(
          'Ödemesi yapılmış işlerde ayrı iptal ve iade akışı uygulanır.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              if (GoRouter.maybeOf(context) != null) {
                context.push('/jobs');
              }
            },
            child: const Text('İşlerime git'),
          ),
        ],
      ),
    );
    return;
  }

  final bool localSample = ref.read(localSampleMediaProvider);
  final String? thumb = lead.photos.isNotEmpty
      ? lead.photos.first
      : (localSample && lead.leadId == 1
          ? 'assets/brand/ustanomi_sample_dolap.png'
          : null);
  final String offerImpact = lead.offersCount > 0
      ? '${lead.offersCount} teklif etkilenecek'
      : 'Bekleyen teklif yok';

  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final bool? ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext ctx) {
      final UstanomiColors dc = ctx.colors;
      return Dialog(
        backgroundColor: dc.bgPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: dc.accentCoral.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.info_outline_rounded,
                    color: dc.accentCoral,
                    size: 26,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Talep iptal edilsin mi?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Bu talep kapanır ve bekleyen teklifler geçerliliğini kaybeder.',
                textAlign: TextAlign.center,
                style: TextStyle(color: dc.textMuted, fontSize: 13.5),
              ),
              const SizedBox(height: 16),
              Material(
                color: dc.bgSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: dc.borderSubtle),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: Row(
                        children: <Widget>[
                          _LeadThumb(
                            photoUrl: thumb,
                            photosForStrip: lead.photos,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  lead.serviceTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  offerImpact,
                                  style: TextStyle(
                                      color: dc.textMuted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _rowDivider(dc),
                    ListTile(
                      key: const Key('cancel-lead-dismiss-row'),
                      leading:
                          Icon(Icons.arrow_back_rounded, color: dc.textMuted),
                      title: const Text(
                        'Vazgeç',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      trailing: Icon(Icons.chevron_right_rounded,
                          color: dc.textMuted),
                      onTap: () => Navigator.of(ctx).pop(false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('confirm-cancel-lead-cta'),
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.accentCoral,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
                child: const Text('Talebi iptal et'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (ok != true) return;
  try {
    final Lead cancelled =
        await ref.read(leadsProvider.notifier).cancel(lead.leadId);
    final Lead closedView = Lead(
      leadId: cancelled.leadId,
      serviceTitle: lead.serviceTitle,
      category: lead.category,
      city: lead.city,
      district: lead.district,
      details: lead.details,
      urgency: lead.urgency,
      state: cancelled.state,
      ownerCustomerId: cancelled.ownerCustomerId,
      photos: lead.photos.isNotEmpty ? lead.photos : cancelled.photos,
      offersCount: lead.offersCount,
    );
    messenger
        ?.showSnackBar(const SnackBar(content: Text('Talep iptal edildi.')));
    if (!context.mounted) return;
    if (GoRouter.maybeOf(context) != null) {
      await context.push('/requests/${closedView.leadId}/closed',
          extra: closedView);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LeadClosedScreen(lead: closedView),
        ),
      );
    }
  } on ApiException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// 064: Talep kapandı (`060 → 064 → 044`, kapanan talepte ek ücret yok).
class LeadClosedScreen extends ConsumerWidget {
  const LeadClosedScreen({super.key, required this.lead});

  final Lead lead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final GoRouter? router = GoRouter.maybeOf(context);
    final String? thumb = lead.photos.isNotEmpty
        ? lead.photos.first
        : (localSample ? 'assets/brand/ustanomi_sample_dolap.png' : null);

    void openNewRequest({required bool prefill}) {
      final String target = prefill
          ? Uri(
              path: '/requests/new',
              queryParameters: <String, String>{
                if (lead.serviceTitle.trim().isNotEmpty)
                  'title': lead.serviceTitle.trim(),
                if (lead.category.trim().isNotEmpty)
                  'category': lead.category.trim(),
                if (lead.city.trim().isNotEmpty) 'city': lead.city.trim(),
              },
            ).toString()
          : '/requests/new';
      if (router != null) {
        router.push(target);
      } else {
        Navigator.of(context).maybePop();
      }
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Talep kapandı',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Kapanan talep yenisi oluşturulmadan tekrar ücretlendirilmez.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: router == null
          ? null
          : FloatingNavBar(
              items: const <FloatingNavItem>[
                FloatingNavItem(
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home,
                    label: 'Ana Sayfa'),
                FloatingNavItem(
                    icon: Icons.search,
                    selectedIcon: Icons.search,
                    label: 'Keşfet'),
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
            ),
      body: Column(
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
                  'Bu talep artık yeni teklif almıyor.',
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
                        key: const Key('closed-old-offers-row'),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        leading: _LeadThumb(
                          photoUrl: thumb,
                          photosForStrip: lead.photos,
                        ),
                        title: Text(
                          lead.serviceTitle,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15.5),
                        ),
                        subtitle: Text(
                          'Eski teklifleri görüntüle',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        onTap: router == null
                            ? null
                            : () => router.push(
                                '/requests/${lead.leadId}/offers',
                                extra: lead),
                      ),
                      _rowDivider(c),
                      ListTile(
                        key: const Key('closed-edit-details-row'),
                        leading: Icon(Icons.edit_outlined, color: c.textMuted),
                        title: const Text(
                          'Ayrıntıları düzenle',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => openNewRequest(prefill: true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Kapanan talep yenisi oluşturulmadan tekrar ücretlendirilmez.',
                  key: const Key('closed-no-recharge-note'),
                  style: TextStyle(color: c.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          _BottomPrimaryCta(
            buttonKey: const Key('closed-new-request-cta'),
            label: 'Yeni talep oluştur',
            onPressed: () => openNewRequest(prefill: false),
          ),
        ],
      ),
    );
  }
}

/// 055–058 Pro panel: İş fırsatları, Tekliflerim, İşlerim, Taleplerim.
class _ProHome extends ConsumerStatefulWidget {
  const _ProHome({this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<_ProHome> createState() => _ProHomeState();
}

class _ProHomeState extends ConsumerState<_ProHome>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(
    length: 4,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 3),
  );

  @override
  void didUpdateWidget(covariant _ProHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int next = widget.initialTab.clamp(0, 3);
    if (next != oldWidget.initialTab && _tab.index != next) {
      _tab.index = next;
    }
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        title: const Text('Usta paneli',
            style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: c.bgPrimary,
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(
                  content: Text(
                    'Aldığınız işler ile hizmet alan olarak açtığınız talepler ayrı listelenir.',
                  ),
                ),
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          labelColor: c.textPrimary,
          unselectedLabelColor: c.textMuted,
          indicatorColor: c.cta,
          isScrollable: false,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          labelStyle:
              const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
          unselectedLabelStyle:
              const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
          tabs: const <Widget>[
            Tab(text: 'İş fırsatları'),
            Tab(text: 'Tekliflerim'),
            Tab(text: 'İşlerim'),
            Tab(text: 'Taleplerim'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: <Widget>[
          const _ProOpportunitiesTab(),
          _MyOffersList(onBrowseLeads: () => _tab.animateTo(0)),
          const _ProJobsTab(),
          const _OwnLeadsTab(),
        ],
      ),
    );
  }
}

/// 055: Valid & open opportunities addressed to this pro or open market.
class _ProOpportunitiesTab extends ConsumerStatefulWidget {
  const _ProOpportunitiesTab();

  @override
  ConsumerState<_ProOpportunitiesTab> createState() =>
      _ProOpportunitiesTabState();
}

class _ProOpportunitiesTabState extends ConsumerState<_ProOpportunitiesTab> {
  int? _selectedLeadId;

  Future<void> _openOpportunity(Lead lead) async {
    setState(() => _selectedLeadId = lead.leadId);
    await context.push('/requests/${lead.leadId}/offer', extra: lead);
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final int? myId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final AsyncValue<List<Lead>> leads = ref.watch(proLeadsProvider);

    return leads.when(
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
                      style: TextStyle(color: c.textMuted)),
                  TextButton(
                      onPressed: ref.read(proLeadsProvider.notifier).refresh,
                      child: const Text('Tekrar dene')),
                ],
              ),
            ),
      data: (List<Lead> raw) {
        final bool useDemo055 = localSample &&
            ref.watch(leadsRepositoryProvider) is DemoLeadsRepository;
        final List<Lead> source =
            useDemo055 ? _demo055Opportunities(raw, viewerProId: myId) : raw;
        final List<Lead> valid = filterValidProOpportunities(
          source,
          viewerProUserId: myId,
        );

        final Lead? selected = valid.isEmpty
            ? null
            : valid.firstWhere(
                (Lead l) => l.leadId == _selectedLeadId,
                orElse: () => valid.first,
              );

        return Column(
          children: <Widget>[
            Expanded(
              child: RefreshIndicator(
                onRefresh: ref.read(proLeadsProvider.notifier).refresh,
                child: valid.isEmpty
                    ? ListView(
                        children: const <Widget>[
                          EmptyState(
                            icon: Icons.inbox_outlined,
                            title: 'Şu an açık talep yok.',
                            message:
                                'Yeni talepler geldiğinde burada görünür; aşağı çekip yenileyebilirsin.',
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: <Widget>[
                          Text(
                            useDemo055
                                ? 'Selçuklu · Bugünkü fırsatlar'
                                : 'Bugünkü fırsatlar',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Material(
                            color: c.bgSurface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(color: c.borderSubtle),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: <Widget>[
                                for (int i = 0;
                                    i < valid.length;
                                    i++) ...<Widget>[
                                  if (i > 0) _rowDivider(c),
                                  _ProOpportunityRow(
                                    lead: valid[i],
                                    selected:
                                        selected?.leadId == valid[i].leadId,
                                    sampleIndex: useDemo055 ? i : null,
                                    onTap: () => _openOpportunity(valid[i]),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            if (selected != null)
              _BottomPrimaryCta(
                buttonKey: const Key('pro-inspect-first-lead'),
                label: 'İlk talebi incele',
                onPressed: () => _openOpportunity(selected),
              ),
          ],
        );
      },
    );
  }
}

final RegExp _clockTimeRe = RegExp(r'\b\d{1,2}[:.]\d{2}\b');

String _opportunityDetail(Lead lead) {
  final String area = lead.district.isNotEmpty ? lead.district : lead.city;
  if (!lead.isTargeted) return area;
  if (lead.slotStart != null) {
    final DateTime ts = turkeyClock(lead.slotStart!);
    return '${visitDay(ts)} ${visitHour(ts)}';
  }
  final String u = lead.urgency.trim();
  if (_clockTimeRe.hasMatch(u)) return u;
  return area;
}

class _ProOpportunityRow extends StatelessWidget {
  const _ProOpportunityRow({
    required this.lead,
    required this.selected,
    required this.sampleIndex,
    required this.onTap,
  });

  final Lead lead;
  final bool selected;
  final int? sampleIndex;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final String? samplePhoto = sampleIndex == 0
        ? 'assets/brand/ustanomi_sample_dolap.png'
        : (sampleIndex == 1
            ? 'assets/brand/ustanomi_hero_marangoz.png'
            : (sampleIndex == 2
                ? 'assets/brand/ustanomi_sample_emre_2.png'
                : null));
    final String? thumb =
        lead.photos.isNotEmpty ? lead.photos.first : samplePhoto;
    final String tag = lead.isTargeted ? 'Sana özel' : 'Genel talep';
    final String detail = _opportunityDetail(lead);
    return InkWell(
      key: Key('pro-opportunity-${lead.leadId}'),
      onTap: onTap,
      child: Container(
        color: selected ? c.accentAmber.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            _LeadThumb(photoUrl: thumb, photosForStrip: lead.photos),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    lead.serviceTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15.5),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        tag,
                        style: TextStyle(
                          color: lead.isTargeted ? c.accentAmber : c.textMuted,
                          fontSize: 13,
                          fontWeight: lead.isTargeted
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          '· $detail',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.chevron_right_rounded, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}

List<Lead> _demo055Opportunities(List<Lead> existing, {int? viewerProId}) {
  final List<Lead> createdForMe = existing
      .where((Lead l) =>
          l.isOpen &&
          l.leadId < 100 &&
          (!l.isTargeted ||
              (viewerProId != null && l.targetProUserId == viewerProId)))
      .toList(growable: false);
  return <Lead>[
    ...createdForMe,
    Lead(
      leadId: 101,
      serviceTitle: 'Dolap montajı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Malzemeler hazır, üç dolap kapağı montajı.',
      urgency: 'Yarın 10.00',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 7,
      targetProUserId: viewerProId ?? kDemoProUserId,
      photos: const <String>['assets/brand/ustanomi_sample_dolap.png'],
    ),
    const Lead(
      leadId: 102,
      serviceTitle: 'Menteşe ayarı',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Karatay',
      details: 'Üç kapakta ayar gerekiyor.',
      urgency: 'Bu Hafta İçinde',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 8,
      photos: <String>['assets/brand/ustanomi_hero_marangoz.png'],
    ),
    const Lead(
      leadId: 105,
      serviceTitle: 'Kitaplık kurulumu',
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Duvara sabitleme dahil.',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      ownerCustomerId: 10,
      photos: <String>['assets/brand/ustanomi_sample_emre_2.png'],
    ),
  ];
}

/// 056: "Tekliflerim" — bids sent by this pro.
class _MyOffersList extends ConsumerWidget {
  const _MyOffersList({required this.onBrowseLeads});

  final VoidCallback onBrowseLeads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final AsyncValue<List<Offer>> offers = ref.watch(myAllOffersProvider);

    return Column(
      children: <Widget>[
        Expanded(
          child: offers.when(
            loading: () => const SkeletonList(),
            error: (Object e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(userMessage(e),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textMuted)),
                  TextButton(
                      onPressed: () => ref.invalidate(myAllOffersProvider),
                      child: const Text('Tekrar dene')),
                ],
              ),
            ),
            data: (List<Offer> raw) {
              final bool useDemo056 = localSample &&
                  raw.isEmpty &&
                  ref.watch(offersRepositoryProvider) is DemoOffersRepository;
              final List<Offer> list = useDemo056 ? _demo056Offers() : raw;
              return RefreshIndicator(
                onRefresh: () => ref.refresh(myAllOffersProvider.future),
                child: list.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: <Widget>[
                          Text(
                            'Gönderdiğin teklifler',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const EmptyState(
                            icon: Icons.local_offer_outlined,
                            title: 'Henüz teklif vermedin.',
                            message:
                                'İş fırsatları sekmesinden bir talep seç ve fiyatını yaz.',
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: <Widget>[
                          Text(
                            'Gönderdiğin teklifler',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Material(
                            color: c.bgSurface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(color: c.borderSubtle),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: <Widget>[
                                for (int i = 0;
                                    i < list.length;
                                    i++) ...<Widget>[
                                  if (i > 0) _rowDivider(c),
                                  _ProOfferRow(
                                    offer: list[i],
                                    sampleIndex: useDemo056 ? i : null,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
              );
            },
          ),
        ),
        _BottomPrimaryCta(
          buttonKey: const Key('pro-offers-browse-leads'),
          label: 'Fırsatlara bak',
          onPressed: onBrowseLeads,
        ),
      ],
    );
  }
}

class _ProOfferRow extends StatelessWidget {
  const _ProOfferRow({required this.offer, this.sampleIndex});

  final Offer offer;
  final int? sampleIndex;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool live = offer.isOpen;
    final String status = live
        ? (offer.awaitingDecision
            ? 'Onay bekliyor'
            : offer.quote?.expired == true
                ? 'Süresi doldu'
                : offer.stateLabel)
        : (offer.isPending && offer.leadState != null
            ? 'Talep kapandı'
            : offer.stateLabel);
    final String? samplePhoto = sampleIndex == 0
        ? 'assets/brand/ustanomi_sample_dolap.png'
        : (sampleIndex == 1
            ? 'assets/brand/ustanomi_hero_marangoz.png'
            : (sampleIndex == 2
                ? 'assets/brand/ustanomi_sample_emre_2.png'
                : null));
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      onTap: () => context.push('/requests/${offer.leadId}/offer?compose=1'),
      leading:
          _LeadThumb(photoUrl: samplePhoto, photosForStrip: const <String>[]),
      title: Text(
        offer.leadTitle ?? 'Talep #${offer.leadId}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
      ),
      subtitle: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            UstanomiDomain.formatMoneyFromKurus(offer.priceKurus),
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          Text('·', style: TextStyle(color: c.textMuted, fontSize: 13)),
          Text(
            status,
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ],
      ),
      trailing:
          live ? Icon(Icons.chevron_right_rounded, color: c.textMuted) : null,
    );
  }
}

List<Offer> _demo056Offers() => const <Offer>[
      Offer(
        offerId: 5601,
        leadId: 101,
        subMerchantId: 'sm101',
        proDisplayName: 'Emre Yılmaz',
        category: 'Mobilya Montaj',
        priceKurus: 250000,
        estimatedDuration: 'Yarın 10.00',
        warrantyLabel: '6 Ay',
        proposalNote: 'Montaj dahil',
        state: 'PENDING',
        leadTitle: 'Dolap montajı',
      ),
      Offer(
        offerId: 5602,
        leadId: 102,
        subMerchantId: 'sm101',
        proDisplayName: 'Emre Yılmaz',
        category: 'Mobilya Montaj',
        priceKurus: 65000,
        estimatedDuration: 'Bugün',
        warrantyLabel: 'Yok',
        proposalNote: 'Menteşe ayarı',
        state: 'ACCEPTED',
        leadTitle: 'Menteşe ayarı',
      ),
      Offer(
        offerId: 5603,
        leadId: 105,
        subMerchantId: 'sm101',
        proDisplayName: 'Emre Yılmaz',
        category: 'Mobilya Montaj',
        priceKurus: 170000,
        estimatedDuration: 'Esnek',
        warrantyLabel: 'Yok',
        proposalNote: 'Duvar montajı',
        state: 'WITHDRAWN',
        leadTitle: 'Kitaplık montajı',
        leadState: 'EXPIRED',
      ),
    ];

/// 057: "İşlerim" — only jobs assigned to this pro (never own ordered requests).
class _ProJobsTab extends ConsumerWidget {
  const _ProJobsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool showSample057 = localSample;

    return Column(
      children: <Widget>[
        Expanded(
          child: showSample057
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: <Widget>[
                    Text(
                      'Aktif ve biten işler',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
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
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            leading: const _LeadThumb(
                              photoUrl:
                                  'assets/brand/ustanomi_sample_dolap.png',
                              photosForStrip: <String>[],
                            ),
                            title: const Text('Dolap montajı',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15.5)),
                            subtitle: Text('Yarın 10.00 · Planlandı',
                                style: TextStyle(
                                    color: c.textMuted, fontSize: 13)),
                            trailing: Icon(Icons.chevron_right_rounded,
                                color: c.textMuted),
                            onTap: () => context.push('/jobs'),
                          ),
                          _rowDivider(c),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            leading: const _LeadThumb(
                              photoUrl:
                                  'assets/brand/ustanomi_hero_marangoz.png',
                              photosForStrip: <String>[],
                            ),
                            title: const Text('Menteşe ayarı',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15.5)),
                            subtitle: Text('Onay bekliyor',
                                style: TextStyle(
                                    color: c.textMuted, fontSize: 13)),
                            onTap: () => context.push('/jobs'),
                          ),
                          _rowDivider(c),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                            leading: const _LeadThumb(
                              photoUrl:
                                  'assets/brand/ustanomi_sample_emre_2.png',
                              photosForStrip: <String>[],
                            ),
                            title: const Text('Kitaplık kurulumu',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15.5)),
                            subtitle: Text('Tamamlandı',
                                style: TextStyle(
                                    color: c.textMuted, fontSize: 13)),
                            onTap: () => context.push('/jobs'),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        'Aktif ve biten işler',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const Expanded(child: JobsList(proOnly: true)),
                  ],
                ),
        ),
        _BottomPrimaryCta(
          buttonKey: const Key('pro-earnings-cta'),
          label: 'Kazançlarım',
          onPressed: () {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                    'Kazanç özeti için işler ve ödeme profilini inceleyin.'),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 058: "Taleplerim" inside Pro panel — requests opened by this pro as a customer.
class _OwnLeadsTab extends ConsumerWidget {
  const _OwnLeadsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final AsyncValue<List<Lead>> leads = ref.watch(leadsProvider);

    return Column(
      children: <Widget>[
        Expanded(
          child: leads.when(
            loading: () => const SkeletonList(),
            error: (Object e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(userMessage(e),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textMuted)),
                  TextButton(
                      onPressed: ref.read(leadsProvider.notifier).refresh,
                      child: const Text('Tekrar dene')),
                ],
              ),
            ),
            data: (List<Lead> raw) {
              final bool useDemo058 = localSample &&
                  ref.watch(leadsRepositoryProvider) is DemoLeadsRepository;
              final List<Lead> list = useDemo058 ? _demo058OwnLeads(raw) : raw;
              return RefreshIndicator(
                onRefresh: ref.read(leadsProvider.notifier).refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: <Widget>[
                    Text(
                      'Hizmet alan olarak açtığın talepler',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Material(
                      color: c.bgSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(color: c.borderSubtle),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: <Widget>[
                          for (int i = 0; i < list.length; i++) ...<Widget>[
                            if (i > 0) _rowDivider(c),
                            _CustomerLeadRow(
                              lead: list[i],
                              sampleIndex: null,
                              onTap: () => context.push(
                                '/requests/${list[i].leadId}/offers',
                                extra: list[i],
                              ),
                            ),
                          ],
                          if (list.isNotEmpty) _rowDivider(c),
                          ListTile(
                            leading: Icon(Icons.info_outline_rounded,
                                color: c.textMuted),
                            title: const Text(
                              'Kendi talebine teklif veremezsin',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        _BottomPrimaryCta(
          buttonKey: const Key('pro-create-request-cta'),
          label: 'Hizmet talebi oluştur',
          onPressed: () => context.push('/requests/new'),
        ),
      ],
    );
  }
}

List<Lead> _demo058OwnLeads(List<Lead> existing) {
  final List<Lead> extra =
      existing.where((Lead l) => l.leadId != 1).toList(growable: false);
  return <Lead>[
    ...extra,
    const Lead(
      leadId: 581,
      serviceTitle: 'Su arıtma bakımı',
      category: 'Tesisat',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Yıllık bakım ve filtre.',
      urgency: 'Bu Hafta İçinde',
      state: 'OPEN_FOR_OFFERS',
      offersCount: 1,
      photos: <String>['assets/brand/ustanomi_hero_marangoz.png'],
    ),
    const Lead(
      leadId: 582,
      serviceTitle: 'Atölye fotoğrafı',
      category: 'Fotoğraf & Video',
      city: 'Konya',
      district: 'Selçuklu',
      details: 'Ürün çekimi.',
      urgency: 'Esnek',
      state: 'OPEN_FOR_OFFERS',
      offersCount: 0,
      photos: <String>['assets/brand/ustanomi_sample_elif.png'],
    ),
  ];
}

class _LeadThumb extends StatelessWidget {
  const _LeadThumb({required this.photoUrl, required this.photosForStrip});

  final String? photoUrl;
  final List<String> photosForStrip;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    if (photosForStrip.isNotEmpty) {
      return SizedBox(
        width: 48,
        height: 48,
        child: LeadPhotoStrip(photos: photosForStrip, size: 48),
      );
    }
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 48,
          height: 48,
          child: PosterImage(
            url: photoUrl!,
            alignment: Alignment.topCenter,
            fallback: ColoredBox(
              color: c.bgElevated,
              child: Icon(Icons.image_outlined, color: c.textMuted, size: 22),
            ),
          ),
        ),
      );
    }
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: c.bgElevated,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.assignment_outlined, color: c.textMuted, size: 22),
    );
  }
}

class _BottomPrimaryCta extends StatelessWidget {
  const _BottomPrimaryCta({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Container(
      color: c.bgPrimary,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: buttonKey,
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            backgroundColor: c.cta,
            foregroundColor: c.onCta,
            shape: const StadiumBorder(),
            textStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

Widget _rowDivider(UstanomiColors c) => Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: c.borderSubtle,
    );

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
