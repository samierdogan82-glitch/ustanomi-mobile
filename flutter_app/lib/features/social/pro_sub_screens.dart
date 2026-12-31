import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart' show AuthUser;
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../messages/messages_models.dart';
import '../reviews/review_models.dart' show formatRating;
import '../reviews/reviews_section.dart';
import 'business_card.dart' show BusinessCard, showBusinessServicePickerSheet;
import 'pro_details.dart';
import 'pro_profile_screen.dart';
import 'social_models.dart';

void _openMessageWithGuestGuard(
    BuildContext context, WidgetRef ref, ProProfile? p) {
  if (p == null) {
    context.go('/messages');
    return;
  }
  final String msgPath = '/messages/new/${p.userId}';
  if (!ref.read(authControllerProvider).isLoggedIn) {
    context.push(
      Uri(path: '/login', queryParameters: <String, String>{'from': msgPath})
          .toString(),
    );
    return;
  }
  context.push(msgPath,
      extra: ChatPerson(
        userId: p.userId,
        name: p.displayName,
        handle: '@${p.handle}',
        isPro: p.isPro,
        isVerified: p.isVerifiedPro,
      ));
}

/// `/pro/:handle/services` — UST-150 Ekran 034 (`Hizmetler ve fiyatlar`).
class ServicesPricingScreen extends ConsumerWidget {
  const ServicesPricingScreen({super.key, required this.handle});
  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final AsyncValue<ProProfile> profile =
        ref.watch(proProfileProvider(handle));
    final bool localSample = ref.watch(localSampleMediaProvider);
    final ProProfile? p = profile.value;
    final List<PriceItem> menu = p?.details?.priceMenu ?? const <PriceItem>[];

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Hizmetler ve fiyatlar'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Hizmetler ve fiyatlar',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        SizedBox(height: 8),
                        Text('Başlangıç fiyatı kesin tekliften ayrılır.'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (localSample) ...<Widget>[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: AspectRatio(
                                  aspectRatio: 1.85,
                                  child: Image.asset(
                                    'assets/brand/ustanomi_sample_dolap.png',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Text(
                              'Fiyatlar iş kapsamına göre kesinleşir.',
                              style: t.titleMedium?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Material(
                              color: c.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: c.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: <Widget>[
                                  if (menu.isNotEmpty) ...<Widget>[
                                    for (int i = 0;
                                        i < menu.length;
                                        i++) ...<Widget>[
                                      if (i > 0)
                                        Divider(
                                            height: 1,
                                            indent: 16,
                                            endIndent: 16,
                                            color: c.borderSubtle),
                                      _ServiceRowTile(
                                        title: menu[i].title,
                                        subtitle: localSample &&
                                                p?.handle == 'emre.marangoz' &&
                                                menu[i].pricingType ==
                                                    'STARTING_FROM'
                                            ? '${menu[i].priceTl.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (Match m) => '${m[1]}.')} TL’den başlayan fiyatlarla'
                                            : menu[i].priceLabel,
                                        thumbUrl: p != null &&
                                                i < p.posts.length
                                            ? p.posts[i].posterUrl
                                            : (localSample
                                                ? 'assets/brand/ustanomi_sample_dolap.png'
                                                : null),
                                        onTap: () => startQuoteFlow(
                                          context,
                                          loggedIn: ref
                                              .read(authControllerProvider)
                                              .isLoggedIn,
                                          serviceTitle: menu[i].title,
                                          category: p?.professionTitle,
                                          city: p?.city,
                                          proUserId: p != null && p.userId > 0
                                              ? p.userId
                                              : null,
                                          handle: handle,
                                        ),
                                      ),
                                    ],
                                    if (localSample &&
                                        p?.handle ==
                                            'emre.marangoz') ...<Widget>[
                                      Divider(
                                          height: 1,
                                          indent: 16,
                                          endIndent: 16,
                                          color: c.borderSubtle),
                                      _ServiceRowTile(
                                        title: 'Özel ölçü raf',
                                        subtitle: 'Ölçü sonrası fiyat',
                                        thumbUrl: p != null &&
                                                p.posts.length >= 3
                                            ? p.posts[2].posterUrl
                                            : 'assets/brand/ustanomi_sample_emre_3.png',
                                        onTap: () => startQuoteFlow(
                                          context,
                                          loggedIn: ref
                                              .read(authControllerProvider)
                                              .isLoggedIn,
                                          serviceTitle: 'Özel ölçü raf',
                                          category: p?.professionTitle,
                                          city: p?.city,
                                          proUserId: p != null && p.userId > 0
                                              ? p.userId
                                              : null,
                                          handle: handle,
                                        ),
                                      ),
                                    ],
                                  ] else ...<Widget>[
                                    _ServiceRowTile(
                                      title: 'Dolap montajı',
                                      subtitle:
                                          '2.500 TL’den başlayan fiyatlarla',
                                      thumbUrl: localSample
                                          ? 'assets/brand/ustanomi_sample_dolap.png'
                                          : null,
                                      onTap: () => startQuoteFlow(
                                        context,
                                        loggedIn: ref
                                            .read(authControllerProvider)
                                            .isLoggedIn,
                                        serviceTitle: 'Dolap montajı',
                                        category: p?.professionTitle,
                                        city: p?.city,
                                        proUserId: p != null && p.userId > 0
                                            ? p.userId
                                            : null,
                                        handle: handle,
                                      ),
                                    ),
                                    Divider(
                                        height: 1,
                                        indent: 16,
                                        endIndent: 16,
                                        color: c.borderSubtle),
                                    _ServiceRowTile(
                                      title: 'Menteşe ayarı',
                                      subtitle:
                                          '650 TL’den başlayan fiyatlarla',
                                      thumbUrl: localSample
                                          ? 'assets/brand/ustanomi_sample_emre_2.png'
                                          : null,
                                      onTap: () => startQuoteFlow(
                                        context,
                                        loggedIn: ref
                                            .read(authControllerProvider)
                                            .isLoggedIn,
                                        serviceTitle: 'Menteşe ayarı',
                                        category: p?.professionTitle,
                                        city: p?.city,
                                        proUserId: p != null && p.userId > 0
                                            ? p.userId
                                            : null,
                                        handle: handle,
                                      ),
                                    ),
                                    Divider(
                                        height: 1,
                                        indent: 16,
                                        endIndent: 16,
                                        color: c.borderSubtle),
                                    _ServiceRowTile(
                                      title: 'Özel ölçü raf',
                                      subtitle: 'Ölçü sonrası fiyat',
                                      thumbUrl: localSample
                                          ? 'assets/brand/ustanomi_sample_emre_3.png'
                                          : null,
                                      onTap: () => startQuoteFlow(
                                        context,
                                        loggedIn: ref
                                            .read(authControllerProvider)
                                            .isLoggedIn,
                                        serviceTitle: 'Özel ölçü raf',
                                        category: p?.professionTitle,
                                        city: p?.city,
                                        proUserId: p != null && p.userId > 0
                                            ? p.userId
                                            : null,
                                        handle: handle,
                                      ),
                                    ),
                                  ],
                                  Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: c.borderSubtle),
                                  ListTile(
                                    leading: Icon(Icons.shopping_bag_outlined,
                                        color: c.textMuted),
                                    title: const Text('İşletme bilgileri',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    trailing: Icon(Icons.chevron_right_rounded,
                                        color: c.textMuted),
                                    onTap: () =>
                                        context.push('/pro/$handle/business'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton(
                            onPressed: () =>
                                _openMessageWithGuestGuard(context, ref, p),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              backgroundColor: c.cta,
                              foregroundColor: c.onCta,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            child: const Text('Kapsamı sor'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 1,
        onSelect: (int idx) {
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

/// `/pro/:handle/business` — UST-150 Ekran 035 (`Yılmaz Ahşap` işletme detayı).
class BusinessDetailScreen extends ConsumerWidget {
  const BusinessDetailScreen({super.key, required this.handle});
  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final AsyncValue<ProProfile> profile =
        ref.watch(proProfileProvider(handle));
    final bool localSample = ref.watch(localSampleMediaProvider);
    final ProProfile? p = profile.value;
    final BusinessProfile? b = p?.business;
    final String title = b?.displayName ?? p?.displayName ?? 'İşletme';
    final String hours = p?.details?.hoursLabel ?? 'Hafta içi 09.00 – 18.00';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: Text(title),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('İşletme bilgileri',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        SizedBox(height: 8),
                        Text(
                            'İşletme bilgileri, iletişim ve hizmet seçimi aynı yerde toplanır.'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final AuthUser? me = ref.watch(
                    authControllerProvider.select((AuthState a) => a.user));
                final bool isOwnProfile = p != null &&
                    (p.isMe ||
                        (me != null &&
                            ((p.userId > 0 && me.id == p.userId) ||
                                ((me.handle ?? '')
                                        .replaceFirst('@', '')
                                        .toLowerCase() ==
                                    p.handle.toLowerCase()))));
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minHeight),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                if (localSample) ...<Widget>[
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: AspectRatio(
                                      aspectRatio: 1.5,
                                      child: Image.asset(
                                        'assets/brand/ustanomi_sample_dolap.png',
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                Text(
                                  b?.serviceArea.isNotEmpty == true
                                      ? '${b!.serviceArea} bölgesinde yerinde hizmet.'
                                      : 'Selçuklu ve Karatay’da yerinde hizmet.',
                                  style: t.titleMedium?.copyWith(
                                    color: c.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Material(
                                  color: c.bgSurface,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(color: c.borderSubtle),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    children: <Widget>[
                                      ListTile(
                                        leading: Icon(
                                            Icons.work_outline_rounded,
                                            color: c.amberText),
                                        title: const Text('Atölye bilgileri',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(hours),
                                      ),
                                      Divider(height: 1, color: c.borderSubtle),
                                      ListTile(
                                        leading: Icon(Icons.build_outlined,
                                            color: c.amberText),
                                        title: Text(
                                          p?.professionTitle.isNotEmpty == true
                                              ? p!.professionTitle
                                              : 'Mobilya ve montaj',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700),
                                        ),
                                        subtitle: const Text(
                                            'Hizmet kategorisini seç'),
                                        trailing: Icon(
                                            Icons.chevron_right_rounded,
                                            color: c.textMuted),
                                        onTap: () async {
                                          final bool loggedIn = ref
                                              .read(authControllerProvider)
                                              .isLoggedIn;
                                          if (b != null &&
                                              b.categories.isNotEmpty) {
                                            final BusinessCategory? picked =
                                                await showBusinessServicePickerSheet(
                                                    context,
                                                    business: b);
                                            if (picked == null ||
                                                !context.mounted) {
                                              return;
                                            }
                                            startQuoteFlow(
                                              context,
                                              loggedIn: loggedIn,
                                              serviceTitle:
                                                  '${picked.label} – ${b.displayName}',
                                              category: picked.requestCategory,
                                              city: p?.city,
                                              proUserId:
                                                  p != null && p.userId > 0
                                                      ? p.userId
                                                      : null,
                                              handle: handle,
                                            );
                                          } else {
                                            startQuoteFlow(
                                              context,
                                              loggedIn: loggedIn,
                                              serviceTitle: p?.professionTitle
                                                          .isNotEmpty ==
                                                      true
                                                  ? '${p!.professionTitle} – ${p.displayName}'
                                                  : title,
                                              category: p?.professionTitle,
                                              city: p?.city,
                                              proUserId:
                                                  p != null && p.userId > 0
                                                      ? p.userId
                                                      : null,
                                              handle: handle,
                                            );
                                          }
                                        },
                                      ),
                                      Divider(height: 1, color: c.borderSubtle),
                                      const ListTile(
                                        leading: Icon(
                                            Icons.check_circle_rounded,
                                            color: Color(0xFF1F6B4E)),
                                        title: Text('Kimlik doğrulandı',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(
                                            'İşçilik garantisi ayrıca belirtilir'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: FilledButton(
                                onPressed: () =>
                                    _openMessageWithGuestGuard(context, ref, p),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(52),
                                  backgroundColor: c.cta,
                                  foregroundColor: c.onCta,
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700),
                                ),
                                child: const Text('Ustaya yaz'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (b != null) ...<Widget>[
                        const SizedBox(height: 24),
                        BusinessCard(
                          business: b,
                          canRequest: !isOwnProfile,
                          onRequest: (BusinessCategory cat) => startQuoteFlow(
                            context,
                            loggedIn:
                                ref.read(authControllerProvider).isLoggedIn,
                            serviceTitle: '${cat.label} – ${b.displayName}',
                            category: cat.requestCategory,
                            city: p?.city,
                            proUserId:
                                p != null && p.userId > 0 ? p.userId : null,
                            handle: handle,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 1,
        onSelect: (int idx) {
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

/// `/pro/:handle/reviews` — UST-150 Ekran 037 (`Değerlendirmeler`).
class ProReviewsScreen extends ConsumerWidget {
  const ProReviewsScreen({super.key, required this.handle});
  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final TextTheme t = Theme.of(context).textTheme;
    final AsyncValue<ProProfile> profile =
        ref.watch(proProfileProvider(handle));
    final ProProfile? p = profile.value;
    final double avg = p?.ratingAvg ?? 4.9;
    final int count = p?.ratingCount ?? 0;

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Değerlendirmeler'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                showDragHandle: true,
                backgroundColor: c.bgSurface,
                builder: (_) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Değerlendirmeler',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w800)),
                        SizedBox(height: 8),
                        Text(
                            'İş yorumları ile videonun altındaki sosyal yorumlar ayrıdır.'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  formatRating(avg),
                                  style: t.displaySmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                for (int i = 0; i < 5; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(Icons.star_rounded,
                                        size: 28, color: c.cta),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '$count doğrulanmış değerlendirme',
                              style: t.titleMedium?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (p != null)
                              ReviewsSection(
                                proUserId: p.userId,
                                showHeader: false,
                                groupedCard: true,
                              )
                            else
                              const Center(child: CircularProgressIndicator()),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton(
                            onPressed: () {
                              if (context.canPop()) {
                                context.pop();
                              } else {
                                context.go('/pro/$handle');
                              }
                            },
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              backgroundColor: c.cta,
                              foregroundColor: c.onCta,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            child: const Text('Profile dön'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 1,
        onSelect: (int idx) {
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

class _ServiceRowTile extends StatelessWidget {
  const _ServiceRowTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.thumbUrl,
  });

  final String title;
  final String subtitle;
  final String? thumbUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: thumbUrl != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 44,
                height: 44,
                child: PosterImage(
                  url: thumbUrl,
                  alignment: Alignment.topCenter,
                ),
              ),
            )
          : null,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: TextStyle(color: c.textMuted)),
      trailing: Icon(Icons.chevron_right_rounded, color: c.textMuted),
      onTap: onTap,
    );
  }
}
