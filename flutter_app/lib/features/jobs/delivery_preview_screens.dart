import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ustanomi_domain.dart';
import '../auth/auth_controller.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../messages/inbox_screen.dart' show kInboxPath;
import 'job_models.dart';

const String _kDolapPhotoAsset = 'assets/brand/ustanomi_sample_dolap.png';
const String _kProPhotoAsset = 'assets/brand/ustanomi_hero_marangoz.png';

/// Synthetic state payload for screens `070`–`074`.
/// Strictly local preview state: NEVER touches `jobsRepositoryProvider`,
/// live payments, payout triggers, public feed publishing, or server APIs.
class DeliveryPreviewArgs {
  const DeliveryPreviewArgs({
    required this.job,
    this.scheduleLabel = 'Yarın 10.00 – 12.00',
    this.workSummary = 'Üç kapağın montajı tamamlandı.',
    this.deliveryNote = 'Menteşeleri de ayarladım.',
    this.inspectSummary = 'Üç kapak takıldı ve menteşeler ayarlandı.',
    this.deliverySubmittedByPro = false,
  });

  final EscrowJob job;
  final String scheduleLabel;
  final String workSummary;
  final String deliveryNote;
  final String inspectSummary;
  final bool deliverySubmittedByPro;

  DeliveryPreviewArgs copyWith({
    EscrowJob? job,
    String? scheduleLabel,
    String? workSummary,
    String? deliveryNote,
    String? inspectSummary,
    bool? deliverySubmittedByPro,
  }) =>
      DeliveryPreviewArgs(
        job: job ?? this.job,
        scheduleLabel: scheduleLabel ?? this.scheduleLabel,
        workSummary: workSummary ?? this.workSummary,
        deliveryNote: deliveryNote ?? this.deliveryNote,
        inspectSummary: inspectSummary ?? this.inspectSummary,
        deliverySubmittedByPro:
            deliverySubmittedByPro ?? this.deliverySubmittedByPro,
      );
}

/// Guard for `070`: only the assigned pro on a verified funded job may start work.
bool canStartJob070(EscrowJob job, {required int? viewerUserId}) {
  return viewerUserId != null &&
      viewerUserId > 0 &&
      job.masterId != null &&
      job.masterId == viewerUserId &&
      job.customerId != viewerUserId &&
      job.escrowStatus == 'FUNDS_HELD_IN_POOL' &&
      !job.visit.refundPending;
}

/// Guard for `071`: only the assigned pro on an active `WORK_IN_PROGRESS` job
/// sends private delivery approval to the customer (never public share).
bool canSubmitDelivery071(EscrowJob job, {required int? viewerUserId}) {
  return viewerUserId != null &&
      viewerUserId > 0 &&
      job.masterId != null &&
      job.masterId == viewerUserId &&
      job.customerId != viewerUserId &&
      job.escrowStatus == 'WORK_IN_PROGRESS';
}

/// Guard for `072`/`073`: only the customer of a delivered `WORK_IN_PROGRESS`
/// job may approve delivery or raise a delivery dispute.
bool canInspectDelivery072(EscrowJob job, {required int? viewerUserId}) {
  return viewerUserId != null &&
      viewerUserId > 0 &&
      viewerUserId == job.customerId &&
      job.masterId != viewerUserId &&
      job.escrowStatus == 'WORK_IN_PROGRESS' &&
      job.workDoneAt != null;
}

DeliveryPreviewArgs? _resolveDeliveryArgs(
  WidgetRef ref,
  DeliveryPreviewArgs? explicit, {
  required String defaultStatus,
  DateTime? defaultWorkDoneAt,
  bool defaultSubmitted = false,
}) {
  if (explicit != null) return explicit;
  final bool localSample = ref.watch(localSampleMediaProvider);
  if (!localSample) return null;
  return DeliveryPreviewArgs(
    deliverySubmittedByPro: defaultSubmitted,
    job: EscrowJob(
      id: 2048,
      requestCode: 'US-2048',
      customerId: 1,
      masterId: 2,
      category: 'Mobilya Montaj',
      city: 'Konya',
      district: 'Selçuklu',
      title: 'Dolap montajı',
      description: 'Üç kapağın montajı ve menteşe ayarı.',
      amountKurus: 250000,
      escrowStatus: defaultStatus,
      workDoneAt: defaultWorkDoneAt,
      paymentReference: 'US-2048',
      proName: 'Emre Yılmaz',
      proHandle: 'emre.marangoz',
      customerName: 'Elif Kaya',
    ),
  );
}

String _formatTl070(int kurus) {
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

Widget? _deliveryNavBar(BuildContext context) {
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

Widget _roundedPhoto(String assetPath, {double height = 172}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: Image.asset(
        assetPath,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const ColoredBox(
          color: Color(0xFFE7E1D6),
          child: Center(child: Icon(Icons.photo_outlined, size: 32)),
        ),
      ),
    ),
  );
}

/// 070: Randevu ayrıntısı — yalnız atanmış usta doğrulanmış işin başlangıcını bildirir.
class JobAppointment070Screen extends ConsumerWidget {
  const JobAppointment070Screen({
    super.key,
    this.args,
    this.onStarted,
  });

  final DeliveryPreviewArgs? args;
  final ValueChanged<DeliveryPreviewArgs>? onStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final DeliveryPreviewArgs? data = _resolveDeliveryArgs(
      ref,
      args,
      defaultStatus: 'FUNDS_HELD_IN_POOL',
    );
    final int? viewerUserId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Randevu ayrıntısı',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.event_note_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Randevu ayrıntısı için geçerli iş kaydı seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool verifiedFund =
        job.escrowStatus == 'FUNDS_HELD_IN_POOL' && !job.visit.refundPending;
    final bool canStart = canStartJob070(job, viewerUserId: viewerUserId);
    final String place = job.district.isEmpty
        ? job.city
        : '${job.district}, ${job.city}';

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Randevu ayrıntısı',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Yalnız atanmış usta doğrulanmış işin başlangıcını bildirir.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _deliveryNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                _roundedPhoto(_kDolapPhotoAsset, height: 174),
                const SizedBox(height: 16),
                Text(
                  '${job.customerName ?? 'Müşteri'} · ${job.title}',
                  key: const Key('job-070-title'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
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
                            Icon(Icons.place_outlined, color: c.textMuted),
                        title: Text(place,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          'Adres taraflara özel',
                          style: TextStyle(color: c.textMuted, fontSize: 12.5),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading:
                            Icon(Icons.access_time_rounded, color: c.textMuted),
                        title: Text(data.scheduleLabel,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('job-070-verified-row'),
                        leading: Icon(
                          verifiedFund
                              ? Icons.lock_outline_rounded
                              : Icons.info_outline_rounded,
                          color: verifiedFund ? c.textMuted : c.accentCoral,
                        ),
                        title: Text(
                          verifiedFund
                              ? 'Ödeme doğrulandı'
                              : 'Ödeme doğrulanmadı',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: verifiedFund
                                ? c.textPrimary
                                : c.accentCoral,
                          ),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('job-070-message-row'),
                        leading: Icon(Icons.chat_bubble_outline_rounded,
                            color: c.textMuted),
                        title: const Text(
                          'Müşteriye yaz',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Temsili önizleme: müşteri mesajı gerçek ağ açmaz (${job.requestCode}).',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!canStart) ...<Widget>[
                  Text(
                    verifiedFund
                        ? 'Yalnız atanmış usta doğrulanmış işin başlangıcını bildirir.'
                        : 'Ödeme doğrulanmadan veya iptal sürecinde iş başlatılamaz.',
                    key: const Key('job-070-start-guard-note'),
                    style: TextStyle(
                      color: c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                key: const Key('job-070-start-cta'),
                onPressed: canStart
                    ? () {
                        final DeliveryPreviewArgs started = data.copyWith(
                          job: job.withStatus('WORK_IN_PROGRESS'),
                        );
                        if (onStarted != null) {
                          onStarted!(started);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  JobInProgress071Screen(args: started),
                            ),
                          );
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
                child: const Text('İşi başlat'),
              ),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 071: İş devam ediyor — ustanın teslim bildirimi müşteriye özel ulaşır; kamuya açık paylaşım yapılmaz.
class JobInProgress071Screen extends ConsumerWidget {
  const JobInProgress071Screen({
    super.key,
    this.args,
    this.onSubmitted,
  });

  final DeliveryPreviewArgs? args;
  final ValueChanged<DeliveryPreviewArgs>? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final DeliveryPreviewArgs? data = _resolveDeliveryArgs(
      ref,
      args,
      defaultStatus: 'WORK_IN_PROGRESS',
    );
    final int? viewerUserId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('İş devam ediyor',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.handyman_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Devam eden iş için geçerli kayıt seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool canSubmit =
        canSubmitDelivery071(job, viewerUserId: viewerUserId);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'İş devam ediyor',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Ustanın teslim bildirimi müşteriye ulaşır. Kamuya açık paylaşım yapılmaz.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _deliveryNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: _roundedPhoto(_kDolapPhotoAsset, height: 152)),
                    const SizedBox(width: 10),
                    Expanded(child: _roundedPhoto(_kProPhotoAsset, height: 152)),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  data.workSummary,
                  key: const Key('job-071-summary'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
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
                            Icon(Icons.edit_outlined, color: c.textMuted),
                        title: const Text('Teslim notu',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          data.deliveryNote,
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.photo_library_outlined,
                            color: c.textMuted),
                        title: const Text(
                          'İki teslim fotoğrafı eklendi',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('job-071-private-row'),
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: c.accentSecondary,
                          child: const Icon(Icons.check_rounded,
                              size: 16, color: Colors.white),
                        ),
                        title: const Text(
                          'Müşteriyle paylaşım izni var',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Teslim bildirimi yalnız ilgili müşteriye özeldir; kamuya açık akışta paylaşılmaz.',
                  key: const Key('job-071-private-note'),
                  style: TextStyle(color: c.textMuted, fontSize: 12.5),
                ),
                if (!canSubmit) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    'Yalnız atanmış usta başlatılmış işi onaya gönderebilir.',
                    key: const Key('job-071-guard-note'),
                    style: TextStyle(
                      color: c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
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
                key: const Key('job-071-submit-delivery-cta'),
                onPressed: canSubmit
                    ? () {
                        final DeliveryPreviewArgs submitted = data.copyWith(
                          deliverySubmittedByPro: true,
                          job: job
                              .withStatus('WORK_IN_PROGRESS')
                              .withWorkDone(DateTime(2026, 12, 27, 14, 0)),
                        );
                        if (onSubmitted != null) {
                          onSubmitted!(submitted);
                        } else {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  InspectDelivery072Screen(args: submitted),
                            ),
                          );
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
                child: const Text('Onaya gönder'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 072: Teslimi incele — müşteri teslimi inceleyip onay (`073 → 074`) veya itiraz yolunu seçer.
class InspectDelivery072Screen extends ConsumerWidget {
  const InspectDelivery072Screen({
    super.key,
    this.args,
    this.onApproved,
  });

  final DeliveryPreviewArgs? args;
  final ValueChanged<DeliveryPreviewArgs>? onApproved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final DeliveryPreviewArgs? data = _resolveDeliveryArgs(
      ref,
      args,
      defaultStatus: 'WORK_IN_PROGRESS',
      defaultWorkDoneAt: DateTime(2026, 12, 27, 14, 0),
      defaultSubmitted: true,
    );
    final int? viewerUserId =
        ref.watch(authControllerProvider.select((AuthState s) => s.user?.id));

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('Teslimi incele',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.fact_check_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'Teslim incelemesi için geçerli iş kaydı seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final bool canInspect =
        canInspectDelivery072(job, viewerUserId: viewerUserId);

    void notifyIssue() {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          key: const Key('inspect-072-dispute-notice'),
          content: Text(
            'Temsili önizleme: ${job.requestCode} için sorun bildirimi / itiraz açılabilir (gerçek kayıt açılmaz).',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'Teslimi incele',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Müşteri teslimi inceleyip kabul veya itiraz yolunu seçer.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _deliveryNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                _roundedPhoto(_kDolapPhotoAsset, height: 174),
                const SizedBox(height: 16),
                Text(
                  data.inspectSummary,
                  key: const Key('inspect-072-summary'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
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
                        leading: CircleAvatar(
                          radius: 20,
                          backgroundImage: const AssetImage(_kProPhotoAsset),
                          backgroundColor: c.bgElevated,
                        ),
                        title: Text(
                          job.proName ?? 'Usta',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'İşi tamamladığını bildirdi',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          SnackBar(
                            content: Text(
                              '${job.proName ?? 'Usta'} · ${job.title} (${job.requestCode})',
                            ),
                          ),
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
                          'Onaylanacak hizmet',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          _formatTl070(job.amountKurus),
                          key: const Key('inspect-072-amount'),
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('inspect-072-report-issue-row'),
                        leading: Icon(Icons.outlined_flag_rounded,
                            color: c.accentCoral),
                        title: Text(
                          'Sorun bildir',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c.accentCoral,
                          ),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: canInspect ? notifyIssue : null,
                      ),
                    ],
                  ),
                ),
                if (!canInspect) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    'Teslimi yalnız ilgili işin müşterisi inceleyip onaylayabilir veya itiraz edebilir.',
                    key: const Key('inspect-072-guard-note'),
                    style: TextStyle(
                      color: c.accentCoral,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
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
                key: const Key('inspect-072-approve-cta'),
                onPressed: canInspect
                    ? () async {
                        final bool confirmed =
                            await showCompleteConfirm073Sheet(
                          context,
                          data,
                          canApprove: canInspect,
                          onIssueSelected: notifyIssue,
                        );
                        if (!confirmed || !context.mounted) return;
                        final DeliveryPreviewArgs completed = data.copyWith(
                          job: job.withStatus('CUSTOMER_APPROVED_RELEASED'),
                        );
                        if (onApproved != null) {
                          onApproved!(completed);
                        } else {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  TransactionSummary074Screen(args: completed),
                            ),
                          );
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
                child: const Text('İşi onayla'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 073: İş tamamlansın mı? — başlangıçta boş (`_receivedConfirmed = false`), vazgeçilebilir açık onay.
/// Teslim onayı ile banka aktarımı iki ayrı olaydır; bu panel gerçek payout tetiklemez.
Future<bool> showCompleteConfirm073Sheet(
  BuildContext context,
  DeliveryPreviewArgs data, {
  bool canApprove = true,
  VoidCallback? onIssueSelected,
}) async {
  final bool? res = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.colors.bgPrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext sheetCtx) => _CompleteConfirm073Body(
      data: data,
      canApprove: canApprove,
      onIssueSelected: onIssueSelected,
    ),
  );
  return res ?? false;
}

class _CompleteConfirm073Body extends StatefulWidget {
  const _CompleteConfirm073Body({
    required this.data,
    required this.canApprove,
    this.onIssueSelected,
  });

  final DeliveryPreviewArgs data;
  final bool canApprove;
  final VoidCallback? onIssueSelected;

  @override
  State<_CompleteConfirm073Body> createState() =>
      _CompleteConfirm073BodyState();
}

class _CompleteConfirm073BodyState extends State<_CompleteConfirm073Body> {
  // Always unchecked initially so the customer gives explicit confirmation.
  bool _receivedConfirmed = false;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final EscrowJob job = widget.data.job;
    final bool canConfirm = widget.canApprove && _receivedConfirmed;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'İş tamamlansın mı?',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Onayın ardından usta hakedişi işleme alınacak.',
              style: TextStyle(color: c.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: Icon(Icons.credit_card_outlined, color: c.amberText),
              title: const Text('Hizmet bedeli',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                _formatTl070(job.amountKurus),
                key: const Key('confirm-073-amount'),
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ),
            Divider(height: 1, color: c.borderSubtle),
            ListTile(
              key: const Key('confirm-073-received-toggle'),
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _receivedConfirmed
                      ? c.accentSecondary
                      : c.bgSurface,
                  border: Border.all(
                    color: _receivedConfirmed
                        ? c.accentSecondary
                        : c.borderSubtle,
                    width: 1.5,
                  ),
                ),
                child: _receivedConfirmed
                    ? const Icon(Icons.check_rounded,
                        size: 16, color: Colors.white)
                    : null,
              ),
              title: const Text(
                'İşi teslim aldım',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              onTap: () =>
                  setState(() => _receivedConfirmed = !_receivedConfirmed),
            ),
            Divider(height: 1, color: c.borderSubtle),
            ListTile(
              key: const Key('confirm-073-issue-row'),
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: Icon(Icons.outlined_flag_rounded, color: c.accentCoral),
              title: Text(
                'Bir sorun var',
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: c.accentCoral),
              ),
              trailing:
                  Icon(Icons.chevron_right_rounded, color: c.textMuted),
              onTap: () {
                Navigator.of(context).pop(false);
                widget.onIssueSelected?.call();
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Teslim onayı ile banka aktarımı iki ayrı olaydır.',
              key: const Key('confirm-073-not-bank-transfer-note'),
              style: TextStyle(color: c.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('confirm-073-submit-cta'),
              onPressed:
                  canConfirm ? () => Navigator.of(context).pop(true) : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 16),
              ),
              child: const Text('Teslimi onayla'),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const Key('confirm-073-cancel-cta'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 074: İşlem özeti — bu işlem özeti örnektir ve resmî fatura yerine geçmez.
class TransactionSummary074Screen extends ConsumerWidget {
  const TransactionSummary074Screen({
    super.key,
    this.args,
  });

  final DeliveryPreviewArgs? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UstanomiColors c = context.colors;
    final DeliveryPreviewArgs? data = _resolveDeliveryArgs(
      ref,
      args,
      defaultStatus: 'CUSTOMER_APPROVED_RELEASED',
      defaultWorkDoneAt: DateTime(2026, 12, 27, 14, 0),
      defaultSubmitted: true,
    );

    if (data == null) {
      return Scaffold(
        backgroundColor: c.bgPrimary,
        appBar: AppBar(
          leading: backOrHome(context),
          backgroundColor: c.bgPrimary,
          title: const Text('İşlem özeti',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: const Center(
          child: EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Önizleme verisi bulunamadı.',
            message: 'İşlem özeti için geçerli kayıt seçilmedi.',
          ),
        ),
      );
    }

    final EscrowJob job = data.job;
    final String formattedAmount = _formatTl070(job.amountKurus);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        backgroundColor: c.bgPrimary,
        title: const Text(
          'İşlem özeti',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Bu işlem özeti örnektir ve resmî fatura yerine geçmez.',
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _deliveryNavBar(context),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    color: c.accentSecondary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Hizmet bedeli',
                        style: TextStyle(
                          color: c.accentSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formattedAmount,
                        key: const Key('summary-074-amount'),
                        style: TextStyle(
                          color: c.accentSecondary,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '${job.requestCode} · Müşteri kopyası',
                  key: const Key('summary-074-copy-code'),
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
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
                        leading:
                            Icon(Icons.build_outlined, color: c.textMuted),
                        title: Text(
                          job.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          job.proName ?? 'Usta',
                          style: TextStyle(color: c.textMuted, fontSize: 13),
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
                          'Hizmet bedeli',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          formattedAmount,
                          style: TextStyle(color: c.textMuted, fontSize: 13),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: CircleAvatar(
                          radius: 13,
                          backgroundColor: c.accentSecondary,
                          child: const Icon(Icons.check_rounded,
                              size: 16, color: Colors.white),
                        ),
                        title: const Text(
                          'Teslim onaylandı',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        key: const Key('summary-074-fiscal-row'),
                        leading: Icon(Icons.description_outlined,
                            color: c.textMuted),
                        title: const Text(
                          'Mali belgeyi talep et',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => ScaffoldMessenger.maybeOf(context)
                            ?.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Bu işlem özeti örnektir ve resmî fatura yerine geçmez.',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Bu işlem özeti örnektir ve resmî fatura yerine geçmez.',
                  key: const Key('summary-074-sample-note'),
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
                key: const Key('summary-074-review-cta'),
                onPressed: () => ScaffoldMessenger.maybeOf(context)
                    ?.showSnackBar(
                  SnackBar(
                    key: const Key('summary-074-review-notice'),
                    content: Text(
                      'Temsili önizleme: ${job.proName ?? 'Usta'} değerlendirmesi gerçek kayıt açmaz (${job.requestCode}).',
                    ),
                  ),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: c.cta,
                  foregroundColor: c.onCta,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16),
                ),
                child: const Text('Ustayı değerlendir'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
