import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../auth/auth_controller.dart';
import 'lead_models.dart';
import 'leads_repository.dart';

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
          backgroundColor: UstanomiTokens.bgPrimary),
      floatingActionButton: loggedIn
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/requests/new'),
              backgroundColor: UstanomiTokens.accentAmber,
              foregroundColor: UstanomiTokens.bgPrimary,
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
          Text('$e',
              textAlign: TextAlign.center,
              style: const TextStyle(color: UstanomiTokens.textMuted)),
          TextButton(
              onPressed: ref.read(leadsProvider.notifier).refresh,
              child: const Text('Tekrar dene')),
        ]),
      ),
      data: (List<Lead> list) => RefreshIndicator(
        onRefresh: ref.read(leadsProvider.notifier).refresh,
        child: list.isEmpty
            ? ListView(children: const <Widget>[
                SizedBox(height: 120),
                Center(
                    child: Text('Henüz talebiniz yok.',
                        style: TextStyle(color: UstanomiTokens.textMuted))),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int i) => EntranceAnimation(
                    index: i,
                    child: Pressable(child: _LeadCard(lead: list[i]))),
              ),
      ),
    );
  }
}

class _LeadCard extends StatelessWidget {
  const _LeadCard({required this.lead, this.route});
  final Lead lead;

  /// Pro mode pushes the offer screen; customers open the offers list.
  final String? route;

  @override
  Widget build(BuildContext context) {
    final bool open = lead.state == 'OPEN_FOR_OFFERS';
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
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (open
                              ? UstanomiTokens.accentSecondary
                              : UstanomiTokens.textMuted)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(lead.stateLabel,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: open
                                ? UstanomiTokens.accentSecondary
                                : UstanomiTokens.textMuted)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('${lead.category} · ${lead.city} · ${lead.urgency}',
                    style: const TextStyle(
                        color: UstanomiTokens.accentAmber, fontSize: 12)),
                if (lead.details.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(lead.details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: UstanomiTokens.textMuted)),
                ],
              ]),
        ),
      ),
    );
  }
}

/// Pro mode: "Açık talepler" to bid on and "İşlerim" assigned to this pro.
class _ProHome extends ConsumerWidget {
  const _ProHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int me =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id)) ??
            0;
    final AsyncValue<List<Lead>> leads = ref.watch(proLeadsProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Usta paneli'),
          backgroundColor: UstanomiTokens.bgPrimary,
          bottom: const TabBar(tabs: <Widget>[
            Tab(text: 'Açık talepler'),
            Tab(text: 'İşlerim'),
          ]),
        ),
        body: leads.when(
          loading: () => const SkeletonList(),
          error: (Object e, _) => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              Text('$e',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: UstanomiTokens.textMuted)),
              TextButton(
                  onPressed: ref.read(proLeadsProvider.notifier).refresh,
                  child: const Text('Tekrar dene')),
            ]),
          ),
          data: (List<Lead> list) => TabBarView(children: <Widget>[
            _ProLeadList(
              leads: list.where((Lead l) => l.isOpen).toList(growable: false),
              empty: 'Şu an açık talep yok.',
            ),
            _ProLeadList(
              leads: list
                  .where((Lead l) => !l.isOpen || l.isAssignedTo(me))
                  .toList(growable: false),
              empty: 'Henüz atanmış işiniz yok.',
            ),
          ]),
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
              const SizedBox(height: 120),
              Center(
                  child: Text(empty,
                      style: const TextStyle(color: UstanomiTokens.textMuted))),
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
          const Icon(Icons.assignment_outlined,
              size: 56, color: UstanomiTokens.textMuted),
          const SizedBox(height: 12),
          const Text('Taleplerinizi görmek için telefonunuzu doğrulayın.',
              textAlign: TextAlign.center,
              style: TextStyle(color: UstanomiTokens.textMuted)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: () => context.push('/login'),
              child: const Text('Giriş yap')),
        ]),
      ),
    );
  }
}
