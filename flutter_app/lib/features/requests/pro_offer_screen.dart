import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../pro_onboarding/payout_profile.dart';
import '../pro_onboarding/payout_profile_screen.dart';
import 'lead_models.dart';
import 'leads_repository.dart';
import 'offer_models.dart';
import 'offers_repository.dart';
import 'quote_panel.dart';
import '../messages/messages_models.dart';
import '../messages/messages_repository.dart';

/// 059 ("Talep ayrıntısı") and 061 offer composer for a lead.
class ProOfferScreen extends ConsumerStatefulWidget {
  const ProOfferScreen({
    super.key,
    required this.leadId,
    this.lead,
    this.initialCompose = false,
  });
  final int leadId;
  final Lead? lead;
  final bool initialCompose;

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
  late bool _showComposer = widget.initialCompose;
  Offer? _submittedOffer;
  bool _detailsSheetOpen = false;

  Future<void> _openOfferDetailsSheet() async {
    if (_detailsSheetOpen || !mounted) return;
    _detailsSheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: context.colors.bgPrimary,
        builder: (BuildContext ctx) {
          final MediaQueryData mq = MediaQuery.of(ctx);
          return StatefulBuilder(
            builder: (BuildContext sCtx, StateSetter setSheetState) {
              void sync(VoidCallback fn) {
                fn();
                if (mounted) setState(() {});
                setSheetState(() {});
              }

              final EscrowSplitResult? split = _priceKurus > 0
                  ? UstanomiDomain.calculateEscrowSplitKurus(_priceKurus)
                  : null;
              return Padding(
                padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: mq.size.height * 0.84),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  _editing == null
                                      ? 'Fiyat ve teklif ayrıntıları'
                                      : 'Kesin fiyat değişikliği',
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Kapat',
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.of(sCtx).pop(),
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                if (_editing == null)
                                  SegmentedButton<String>(
                                    segments: const <ButtonSegment<String>>[
                                      ButtonSegment(
                                          value: 'FINAL',
                                          label: Text('Kesin fiyat')),
                                      ButtonSegment(
                                          value: 'ESTIMATE',
                                          label: Text('Tahmini fiyat')),
                                    ],
                                    selected: <String>{_kind},
                                    onSelectionChanged: (Set<String> s) =>
                                        sync(() => _kind = s.first),
                                  ),
                                for (int i = 0; i < 4; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: TextField(
                                      controller: _prices[i],
                                      onChanged: (_) => sync(() => _errors =
                                          Map<String, String>.from(_errors)
                                            ..remove('part$i')
                                            ..remove('price')),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: InputDecoration(
                                        labelText: const <String>[
                                          'İşçilik (TL)',
                                          'Malzeme (TL)',
                                          'Yol (TL)',
                                          'Vergi (TL)',
                                        ][i],
                                        errorText: _errors['part$i'] ??
                                            (i == 0 ? _errors['price'] : null),
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                Text(
                                  'Toplam ${_formatCompactTl(_priceKurus)} · Teklif vermek ücretsiz',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                if (_editing != null)
                                  Text(
                                    'Önceki tutar ${UstanomiDomain.formatMoneyFromKurus(_editing!.priceKurus)} · Müşteri onayına kadar değişmez.',
                                  ),
                                if (split != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      'Ödeme sonrası size geçecek '
                                      '${UstanomiDomain.formatMoneyFromKurus(split.proPayoutKurus)}, '
                                      'platform payı '
                                      '${UstanomiDomain.formatMoneyFromKurus(split.platformFeeKurus)}',
                                      style: TextStyle(
                                        color: sCtx.colors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _hours,
                                  onChanged: (_) => sync(() => _errors =
                                      Map<String, String>.from(_errors)
                                        ..remove('hours')),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: 'Fiyat geçerliliği (saat)',
                                    helperText:
                                        'En fazla 336 saat, talep kapanana kadar',
                                    errorText: _errors['hours'],
                                  ),
                                ),
                                TextField(
                                  controller: _exclusions,
                                  onChanged: (_) => sync(() => _errors =
                                      Map<String, String>.from(_errors)
                                        ..remove('exclusions')),
                                  maxLength: 500,
                                  decoration: InputDecoration(
                                    labelText: 'Kapsam dışı işler',
                                    errorText: _errors['exclusions'],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (_editing == null) ...<Widget>[
                                  DropdownMenu<String>(
                                    initialSelection: _duration,
                                    label: const Text('Süre'),
                                    expandedInsets: EdgeInsets.zero,
                                    onSelected: (String? v) {
                                      if (v != null) {
                                        sync(() => _duration = v);
                                      }
                                    },
                                    dropdownMenuEntries: <DropdownMenuEntry<
                                        String>>[
                                      for (final String d in kOfferDurations)
                                        DropdownMenuEntry<String>(
                                            value: d, label: d),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  DropdownMenu<String>(
                                    initialSelection: _warranty,
                                    label: const Text('Ek garanti'),
                                    errorText: _errors['warranty'],
                                    expandedInsets: EdgeInsets.zero,
                                    onSelected: (String? v) {
                                      if (v != null) {
                                        sync(() => _warranty = v);
                                      }
                                    },
                                    dropdownMenuEntries: <DropdownMenuEntry<
                                        String>>[
                                      for (final String w in kOfferWarranties)
                                        DropdownMenuEntry<String>(
                                            value: w, label: w),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    warrantyDetails(_warranty),
                                    style: TextStyle(
                                      color: sCtx.colors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ] else ...<Widget>[
                                  TextButton(
                                    onPressed: _sending ? null : _chooseMessage,
                                    child: Text(_source == null
                                        ? 'Sohbetten mesaj seç'
                                        : 'Seçilen mesajı kaldır'),
                                  ),
                                  if (_source != null)
                                    Text(
                                      _source!.body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  TextButton(
                                    onPressed: _sending
                                        ? null
                                        : () {
                                            Navigator.of(sCtx).pop();
                                            _edit(null);
                                          },
                                    child: const Text('Vazgeç'),
                                  ),
                                ],
                                TextField(
                                  controller: _note,
                                  onChanged: (_) => sync(() => _errors =
                                      Map<String, String>.from(_errors)
                                        ..remove('note')),
                                  minLines: 3,
                                  maxLines: 6,
                                  maxLength: _editing == null
                                      ? OfferDraft.maxNote
                                      : 500,
                                  decoration: InputDecoration(
                                    labelText: _editing == null
                                        ? 'Teklif açıklaması'
                                        : 'Değişiklik nedeni',
                                    hintText:
                                        'Malzeme, keşif, ödeme koşulları…',
                                    errorText: _errors['note'],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          child: FilledButton(
                            key: const Key('offer-details-apply-btn'),
                            onPressed: () => Navigator.of(sCtx).pop(),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              backgroundColor: sCtx.colors.cta,
                              foregroundColor: sCtx.colors.onCta,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            child: const Text('Uygula'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      _detailsSheetOpen = false;
    }
  }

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

  Lead? _lead(bool localSample) {
    if (widget.lead != null) return widget.lead;
    final List<Lead>? list = ref.watch(proLeadsProvider).value;
    if (list != null) {
      for (final Lead l in list) {
        if (l.leadId == widget.leadId) return l;
      }
    }
    if (localSample &&
        ref.watch(leadsRepositoryProvider) is DemoLeadsRepository &&
        widget.leadId == 101) {
      return const Lead(
        leadId: 101,
        serviceTitle: 'Dolap montajı',
        category: 'Mobilya Montaj',
        city: 'Konya',
        district: 'Selçuklu',
        details: 'Kapak değişimi',
        urgency: 'Yarın · 10.00 – 14.00',
        state: 'OPEN_FOR_OFFERS',
        ownerCustomerId: 901,
        targetProUserId: kDemoProUserId,
        targetProHandle: 'emre.marangoz',
      );
    }
    return null;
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
    if (errors.isNotEmpty) {
      await _openOfferDetailsSheet();
      return;
    }
    setState(() => _sending = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final OffersRepository repo = ref.read(offersRepositoryProvider);
      final Offer? editing = _editing;
      if (editing == null) {
        final Offer created = await repo.submit(draft);
        if (!mounted) return;
        ref.invalidate(myOffersProvider(widget.leadId));
        ref.invalidate(myAllOffersProvider);
        ref.invalidate(offersProvider(widget.leadId));
        _edit(null);
        setState(() => _submittedOffer = created);
        messenger.showSnackBar(
          const SnackBar(content: Text('Teklifiniz gönderildi.')),
        );
      } else {
        await repo.propose(editing, draft, messageId: _source?.id);
        if (!mounted) return;
        ref.invalidate(myOffersProvider(widget.leadId));
        ref.invalidate(myAllOffersProvider);
        ref.invalidate(offersProvider(widget.leadId));
        _edit(null);
        messenger.showSnackBar(
          const SnackBar(
              content: Text('Yeni fiyat müşteri onayına gönderildi.')),
        );
      }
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
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final int? myId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));
    final Lead? lead = _lead(localSample);
    final bool isOwnLead = lead != null &&
        myId != null &&
        lead.ownerCustomerId > 0 &&
        lead.ownerCustomerId == myId;
    final bool isForeignPrivateLead = lead != null &&
        lead.isTargeted &&
        (myId == null || lead.targetProUserId != myId);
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
        !isOwnLead &&
        !isForeignPrivateLead &&
        (lead?.isOpen ??
            (knownState == null || knownState == 'OPEN_FOR_OFFERS'));
    final Offer? pending = mine.value?.where((o) => o.isPending).firstOrNull;
    final bool canBid = open;
    final bool hasRouter = GoRouter.maybeOf(context) != null;
    final bool showSent062 =
        _showComposer && _submittedOffer != null && _editing == null;
    final String appBarTitle = showSent062
        ? 'Teklifin gönderildi'
        : _showComposer
            ? (_editing == null ? 'Teklif ver' : 'Kesin fiyat değişikliği')
            : 'Talep ayrıntısı';
    final String infoTooltipMessage = showSent062
        ? 'Teklif kabul edilmeden başlatma veya tahsilat yapılamaz.'
        : _showComposer
            ? 'Usta teklifi yollamadan komisyonu ve tahmini payını görür.'
            : 'Açık adres, iş kesinleştikten sonra paylaşılır.';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: showSent062
            ? IconButton(
                tooltip: 'Geri',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _submittedOffer = null),
              )
            : _showComposer && !widget.initialCompose
                ? IconButton(
                    tooltip: 'Geri',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _showComposer = false),
                  )
                : backOrHome(context),
        title: Text(
          appBarTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: c.bgPrimary,
        actions: <Widget>[
          IconButton(
            key: const Key('lead-privacy-info-btn'),
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline),
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(infoTooltipMessage)),
            ),
          ),
        ],
      ),
      bottomNavigationBar: hasRouter
          ? FloatingNavBar(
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
              onSelect: (int index) => context.go(
                const <String>[
                  '/feed',
                  '/explore',
                  '/requests',
                  '/profile'
                ][index],
              ),
              onAction: () => showCreateSheet(context),
              actionTooltip: 'Oluştur',
            )
          : null,
      body: isForeignPrivateLead
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: _Banner(text: 'Bu özel talep size açık değil.'),
            )
          : showSent062
              ? _Offer062SentView(
                  offer: _submittedOffer!,
                  leadTitle: lead?.serviceTitle,
                  onUpdate: _submittedOffer!.canRevise
                      ? () {
                          final Offer current = _submittedOffer!;
                          setState(() => _submittedOffer = null);
                          _edit(current);
                        }
                      : null,
                  onWithdraw: () async {
                    final Offer current = _submittedOffer!;
                    final bool withdrew = await _withdraw(
                      context,
                      ref,
                      current,
                      leadTitle: lead?.serviceTitle,
                    );
                    if (withdrew && context.mounted) {
                      setState(() => _submittedOffer = null);
                      if (hasRouter) {
                        context.go('/requests?tab=0');
                      }
                    }
                  },
                  onReturnToOffers: () {
                    if (hasRouter) {
                      context.go('/requests?tab=1');
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                )
              : _showComposer
                  ? Column(
                      children: <Widget>[
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                if (isOwnLead)
                                  const _Banner(
                                      text: 'Kendi talebine teklif veremezsin.')
                                else if (!open) ...<Widget>[
                                  _Banner(
                                      text: _closedNotice ??
                                          'Bu talep yeni tekliflere kapalı (${lead?.stateLabel ?? 'kapalı'}).'),
                                  const SizedBox(height: 16),
                                ] else if (pending == null || _editing != null)
                                  _OfferForm(
                                    lead: lead,
                                    localSample: localSample,
                                    isDemoRepo:
                                        ref.watch(leadsRepositoryProvider)
                                            is DemoLeadsRepository,
                                    hours: _hours,
                                    editing: _editing,
                                    note: _note,
                                    duration: _duration,
                                    errors: _errors,
                                    priceKurus: _priceKurus,
                                    onEditDetails: _openOfferDetailsSheet,
                                  ),
                                if (pending != null ||
                                    (mine.value?.isNotEmpty ??
                                        false)) ...<Widget>[
                                  const SizedBox(height: 16),
                                  const Text('Tekliflerim',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16)),
                                  const SizedBox(height: 8),
                                ] else if (!localSample) ...<Widget>[
                                  const SizedBox(height: 8),
                                ],
                                ...switch (mine) {
                                  AsyncValue<List<Offer>>(
                                    hasValue: true,
                                    :final value
                                  )
                                      when value != null =>
                                    value.isEmpty
                                        ? (localSample
                                            ? const <Widget>[]
                                            : <Widget>[
                                                Text(
                                                  'Bu talebe henüz teklif vermediniz.',
                                                  style: TextStyle(
                                                      color: c.textMuted,
                                                      fontSize: 12.5),
                                                ),
                                              ])
                                        : <Widget>[
                                            for (final Offer o
                                                in value) ...<Widget>[
                                              _MyOfferTile(
                                                offer: o,
                                                onWithdraw: o.isPending &&
                                                        _editing == null &&
                                                        !_sending
                                                    ? () async {
                                                        final bool withdrew =
                                                            await _withdraw(
                                                          context,
                                                          ref,
                                                          o,
                                                          leadTitle: lead
                                                              ?.serviceTitle,
                                                        );
                                                        if (withdrew &&
                                                            context.mounted &&
                                                            hasRouter) {
                                                          context.go(
                                                              '/requests?tab=0');
                                                        }
                                                      }
                                                    : null,
                                              ),
                                              QuotePanel(offer: o),
                                              if (open &&
                                                  o.canRevise &&
                                                  _editing == null)
                                                OutlinedButton(
                                                    onPressed: () => _edit(o),
                                                    child: const Text(
                                                        'Yeni fiyat öner')),
                                            ],
                                          ],
                                  AsyncValue<List<Offer>>(
                                    hasError: true,
                                    :final error
                                  ) =>
                                    <Widget>[
                                      Text(userMessage(error),
                                          style: TextStyle(color: c.textMuted))
                                    ],
                                  _ => const <Widget>[ShimmerBox(height: 48)],
                                },
                              ],
                            ),
                          ),
                        ),
                        if (open && (pending == null || _editing != null))
                          Container(
                            color: c.bgPrimary,
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                key: const Key('offer-submit-free-cta'),
                                onPressed: _sending ? null : _submit,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                  backgroundColor: c.cta,
                                  foregroundColor: c.onCta,
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16),
                                ),
                                child: _sending
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : Text(_editing == null
                                        ? 'Ücretsiz teklif gönder'
                                        : 'Onaya gönder'),
                              ),
                            ),
                          ),
                      ],
                    )
                  : Column(
                      children: <Widget>[
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            children: <Widget>[
                              if (lead != null)
                                _Lead059Body(
                                  lead: lead,
                                  localSample: localSample,
                                  isDemoRepo: ref.watch(leadsRepositoryProvider)
                                      is DemoLeadsRepository,
                                )
                              else
                                _Banner(
                                  text:
                                      'Talep #${widget.leadId} için ayrıntı bulunamadı.',
                                ),
                              if (isOwnLead) ...<Widget>[
                                const SizedBox(height: 12),
                                const _Banner(
                                    text: 'Kendi talebine teklif veremezsin.'),
                              ] else if (!open) ...<Widget>[
                                const SizedBox(height: 12),
                                _Banner(
                                  text: _closedNotice ??
                                      'Bu talep yeni tekliflere kapalı (${lead?.stateLabel ?? 'kapalı'}).',
                                ),
                              ],
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              key: const Key('lead-prepare-offer-cta'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                backgroundColor: c.cta,
                                foregroundColor: c.onCta,
                                shape: const StadiumBorder(),
                                textStyle: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                              onPressed: canBid
                                  ? () => setState(() => _showComposer = true)
                                  : null,
                              child: const Text('Teklif hazırla'),
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }
}

class _Lead059Body extends StatelessWidget {
  const _Lead059Body({
    required this.lead,
    required this.localSample,
    required this.isDemoRepo,
  });

  final Lead lead;
  final bool localSample;
  final bool isDemoRepo;

  String _areaText() {
    if (lead.district.isNotEmpty && lead.city.isNotEmpty) {
      return '${lead.district}, ${lead.city}';
    }
    if (lead.city.isNotEmpty) return lead.city;
    return lead.district;
  }

  String _timeText() {
    if (lead.slotStart != null && lead.slotEnd != null) {
      final DateTime from = turkeyClock(lead.slotStart!);
      final DateTime to = turkeyClock(lead.slotEnd!);
      return '${visitDay(from)} · ${visitHour(from)} – ${visitHour(to)}';
    }
    if (localSample &&
        isDemoRepo &&
        lead.leadId == 101 &&
        (lead.urgency == 'Esnek' || lead.urgency == 'Yarın 10.00')) {
      return 'Yarın · 10.00 – 14.00';
    }
    return lead.urgency.isNotEmpty ? lead.urgency : 'Tarih belirtilmedi';
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final String area = _areaText();
    final String subtitle = lead.isTargeted
        ? (area.isEmpty ? 'Sana özel' : 'Sana özel · $area')
        : area;
    final String? photoUrl = lead.photos.isNotEmpty
        ? lead.photos.first
        : (localSample && isDemoRepo && lead.leadId == 101
            ? 'assets/brand/ustanomi_sample_dolap.png'
            : null);
    final String workText = <String>[
      if (lead.serviceTitle.trim().isNotEmpty) lead.serviceTitle.trim(),
      if (lead.details.trim().isNotEmpty) lead.details.trim(),
    ].join(' · ');
    final String customerName = localSample && isDemoRepo && lead.leadId == 101
        ? 'Elif Kaya'
        : 'Müşteri';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (photoUrl != null) ...<Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: PosterImage(
                url: photoUrl,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (subtitle.isNotEmpty) ...<Widget>[
          Text(
            subtitle,
            style: TextStyle(
              color: c.textMuted,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusLg),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            children: <Widget>[
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: <Widget>[
                    localSample && isDemoRepo && lead.leadId == 101
                        ? const ClipOval(
                            child: SizedBox(
                              width: 30,
                              height: 30,
                              child: PosterImage(
                                url: 'assets/brand/ustanomi_sample_elif.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                          )
                        : CircleAvatar(
                            radius: 15,
                            backgroundColor: c.bgElevated,
                            child: Icon(Icons.person_outline,
                                size: 17, color: c.textMuted),
                          ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        customerName,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      'Müşteri',
                      style: TextStyle(color: c.textMuted, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: c.borderSubtle),
              _Detail059Row(
                icon: Icons.home_repair_service_outlined,
                text: workText.isEmpty ? 'Ayrıntı yok' : workText,
              ),
              Divider(height: 1, thickness: 1, color: c.borderSubtle),
              _Detail059Row(
                icon: Icons.calendar_today_outlined,
                text: _timeText(),
              ),
              Divider(height: 1, thickness: 1, color: c.borderSubtle),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.percent_outlined, size: 19, color: c.textMuted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Teklif verme ücreti',
                        style: TextStyle(fontSize: 14.5, color: c.textPrimary),
                      ),
                    ),
                    Text(
                      '0 TL',
                      style: UstanomiTokens.tabularMono.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Açık adres, iş kesinleştikten sonra paylaşılır.',
          key: const Key('lead-address-privacy-note'),
          style: TextStyle(
            color: c.textMuted,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _Detail059Row extends StatelessWidget {
  const _Detail059Row({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 19, color: c.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 14.5, color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// 063: "Teklifi geri çek?" modal confirmation; returns true if withdrawn (`→ 055`).
Future<bool> _withdraw(
  BuildContext context,
  WidgetRef ref,
  Offer o, {
  String? leadTitle,
}) async {
  final UstanomiColors c = context.colors;
  final String title = (leadTitle ?? o.leadTitle ?? '').trim().isNotEmpty
      ? (leadTitle ?? o.leadTitle!).trim()
      : 'Talep #${o.leadId}';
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
                'Teklifi geri çek?',
                key: Key('withdraw-dialog-title'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Müşteri bu teklifi artık seçemeyecek.',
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
                    ListTile(
                      leading:
                          Icon(Icons.credit_card_outlined, color: dc.textMuted),
                      title: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        _formatCompactTl(o.priceKurus),
                        style: TextStyle(color: dc.textMuted, fontSize: 13),
                      ),
                    ),
                    Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: dc.borderSubtle),
                    ListTile(
                      key: const Key('withdraw-dismiss-row'),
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
                key: const Key('confirm-withdraw-offer-cta'),
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.accentCoral,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
                child: const Text('Teklifi geri çek'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (ok != true || !context.mounted) return false;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(offersRepositoryProvider).withdraw(o.offerId);
    ref.invalidate(myOffersProvider(o.leadId));
    ref.invalidate(myAllOffersProvider);
    ref.invalidate(offersProvider(o.leadId));
    messenger
        .showSnackBar(const SnackBar(content: Text('Teklif geri çekildi.')));
    return true;
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

String _formatCompactTl(int kurus) {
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

class _Offer062SentView extends StatelessWidget {
  const _Offer062SentView({
    required this.offer,
    required this.leadTitle,
    required this.onUpdate,
    required this.onWithdraw,
    required this.onReturnToOffers,
  });

  final Offer offer;
  final String? leadTitle;
  final VoidCallback? onUpdate;
  final VoidCallback onWithdraw;
  final VoidCallback onReturnToOffers;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Column(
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
                    color: c.accentSecondary.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    color: c.accentSecondary,
                    size: 34,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Müşterinin seçimini bekliyorsun.',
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
                      leading:
                          Icon(Icons.credit_card_outlined, color: c.textMuted),
                      title: const Text(
                        'Teklif bedeli',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        _formatCompactTl(offer.priceKurus),
                        key: const Key('offer-sent-compact-amount'),
                        style: TextStyle(color: c.textMuted, fontSize: 13),
                      ),
                      trailing: Text(
                        offer.stateLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: c.textMuted,
                        ),
                      ),
                    ),
                    Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: c.borderSubtle),
                    ListTile(
                      key: const Key('offer-sent-update-row'),
                      leading: Icon(Icons.edit_outlined, color: c.textMuted),
                      title: const Text(
                        'Teklifini güncelle',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: c.textMuted),
                      onTap: onUpdate,
                    ),
                    Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: c.borderSubtle),
                    ListTile(
                      key: const Key('offer-sent-withdraw-row'),
                      leading: Icon(Icons.close_rounded, color: c.accentCoral),
                      title: Text(
                        'Geri çek',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: c.accentCoral,
                        ),
                      ),
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: c.textMuted),
                      onTap: onWithdraw,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Teklif kabul edilmeden başlatma veya tahsilat yapılamaz.',
                key: const Key('offer-sent-escrow-guard-note'),
                style: TextStyle(color: c.textMuted, fontSize: 12.5),
              ),
            ],
          ),
        ),
        Container(
          color: c.bgPrimary,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('offer-sent-back-offers-cta'),
              onPressed: onReturnToOffers,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              child: const Text('Tekliflerime dön'),
            ),
          ),
        ),
      ],
    );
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
    required this.lead,
    required this.localSample,
    required this.isDemoRepo,
    required this.hours,
    required this.editing,
    required this.note,
    required this.duration,
    required this.errors,
    required this.priceKurus,
    required this.onEditDetails,
  });

  final Lead? lead;
  final bool localSample;
  final bool isDemoRepo;
  final TextEditingController hours;
  final Offer? editing;
  final TextEditingController note;
  final String duration;
  final Map<String, String> errors;
  final int priceKurus;
  final VoidCallback onEditDetails;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final EscrowSplitResult? split = priceKurus > 0
        ? UstanomiDomain.calculateEscrowSplitKurus(priceKurus)
        : null;
    final int commissionKurus = split?.platformFeeKurus ?? 0;
    final int netKurus = split?.proPayoutKurus ?? 0;
    final String leadHeading = lead == null
        ? 'Teklif özeti'
        : <String>[
            lead!.serviceTitle,
            if (lead!.district.isNotEmpty)
              lead!.district
            else if (lead!.city.isNotEmpty)
              lead!.city,
          ].join(' · ');
    final String scheduleLabel = () {
      if (lead?.slotStart != null) {
        final DateTime d = turkeyClock(lead!.slotStart!);
        return '${visitDay(d)} · ${visitHour(d)}';
      }
      if (localSample && isDemoRepo && lead?.leadId == 101) {
        return 'Yarın · 10.00';
      }
      return (lead?.urgency ?? '').isNotEmpty ? lead!.urgency : duration;
    }();
    final String scopeText = note.text.trim().isNotEmpty
        ? note.text.trim()
        : ((lead?.details ?? '').trim().isNotEmpty
            ? lead!.details.trim()
            : 'Kapsam ve fiyat kalemlerini düzenle');
    final String validityHours =
        hours.text.trim().isNotEmpty ? '${hours.text.trim()} saat' : '24 saat';

    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 061 Dark hero summary card showing commission & net pro payout before sending.
          Material(
            color: const Color(0xFF1C1710),
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('offer-hero-edit-trigger'),
              onTap: onEditDetails,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Teklif tutarı',
                            style: TextStyle(
                              color: Color(0xFFD6CEC2),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.edit_outlined,
                          color: Color(0xFFA89F91),
                          size: 16,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatCompactTl(priceKurus),
                      key: const Key('offer-compose-total'),
                      style: UstanomiTokens.tabularMono.copyWith(
                        color: c.cta,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                'Platform komisyonu',
                                style: TextStyle(
                                    color: Color(0xFFD6CEC2), fontSize: 13),
                              ),
                              Text(
                                '%12',
                                style: TextStyle(
                                    color: Color(0xFFA89F91), fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatCompactTl(commissionKurus),
                          key: const Key('offer-compose-commission'),
                          style: UstanomiTokens.tabularMono.copyWith(
                            color: const Color(0xFFF7F2EA),
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Text(
                            'Tahmini usta payı',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Color(0xFFD6CEC2), fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatCompactTl(netKurus),
                          key: const Key('offer-compose-net'),
                          style: UstanomiTokens.tabularMono.copyWith(
                            color: c.cta,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            leadHeading,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: c.bgSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: c.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                ListTile(
                  key: const Key('offer-scope-row'),
                  dense: true,
                  onTap: onEditDetails,
                  leading: Icon(Icons.edit_outlined, color: c.textMuted),
                  title: const Text('Kapsam',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    scopeText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                ),
                Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: c.borderSubtle),
                ListTile(
                  key: const Key('offer-schedule-row'),
                  dense: true,
                  onTap: onEditDetails,
                  leading: Icon(Icons.access_time_rounded, color: c.textMuted),
                  title: const Text('Randevu',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    scheduleLabel,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                ),
                Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: c.borderSubtle),
                ListTile(
                  key: const Key('offer-validity-row'),
                  dense: true,
                  onTap: onEditDetails,
                  leading: Icon(Icons.description_outlined, color: c.textMuted),
                  title: const Text('Geçerlilik',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    validityHours,
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          if (editing != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'Önceki tutar ${UstanomiDomain.formatMoneyFromKurus(editing!.priceKurus)} · Müşteri onayına kadar değişmez.',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ],
          if (errors.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              errors.values.first,
              style: TextStyle(
                color: c.accentCoral,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ]);
  }
}
