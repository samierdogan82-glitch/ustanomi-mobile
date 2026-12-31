import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/router.dart' show UstanomiShell;
import '../../app/theme.dart';
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import 'lead_models.dart';
import 'lead_photo_strip.dart';

Widget? _requestsNavBar(BuildContext context) {
  final GoRouter? router = GoRouter.maybeOf(context);
  if (router == null) return null;
  return FloatingNavBar(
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
  );
}

IconButton _infoAction(BuildContext context, String message) => IconButton(
      tooltip: 'Bilgi',
      icon: Icon(Icons.info_outline_rounded, color: context.colors.textPrimary),
      onPressed: () {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(message)));
      },
    );

/// 045: İşin fotoğrafları — view, add, remove up to [Lead.maxPhotos] photos.
class RequestPhotosScreen extends ConsumerStatefulWidget {
  const RequestPhotosScreen({super.key, required this.initialPhotos});
  final List<String> initialPhotos;

  @override
  ConsumerState<RequestPhotosScreen> createState() =>
      _RequestPhotosScreenState();
}

class _RequestPhotosScreenState extends ConsumerState<RequestPhotosScreen> {
  late List<String> _photos = List<String>.of(widget.initialPhotos);

  Future<void> _pick({bool single = false}) async {
    final int remaining = Lead.maxPhotos - _photos.length;
    if (remaining <= 0) return;
    List<String> picked;
    try {
      picked = await ref.read(leadPhotoPickerProvider)(single ? 1 : remaining);
    } on PlatformException {
      picked = const <String>[];
    }
    if (!mounted) return;
    if (picked.isEmpty && ref.read(localSampleMediaProvider)) {
      picked = const <String>[
        'assets/brand/ustanomi_sample_dolap.png',
        'assets/brand/ustanomi_hero_marangoz.png',
      ].where((String p) => !_photos.contains(p)).take(remaining).toList();
    }
    if (picked.isEmpty) return;
    setState(() {
      _photos = <String>[..._photos, ...picked].take(Lead.maxPhotos).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('İşin fotoğrafları',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          _infoAction(context,
              'Görüntüler açıklamayı destekler. Yükleme sınırı sunucuyla eşleşir.'),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: <Widget>[
                if (_photos.isNotEmpty) ...<Widget>[
                  SizedBox(
                    height: 150,
                    child: Row(
                      children: <Widget>[
                        for (int i = 0;
                            i < _photos.length && i < 2;
                            i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: LeadPhotoThumb(
                                    url: _photos[i],
                                    size: 180,
                                  ),
                                ),
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: InkWell(
                                    onTap: () =>
                                        setState(() => _photos.removeAt(i)),
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: c.bgPrimary.withAlpha(220),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.close,
                                          size: 14, color: c.textPrimary),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  '${_photos.length} fotoğraf eklendi. En fazla ${Lead.maxPhotos} fotoğraf.',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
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
                        leading: Icon(Icons.photo_library_outlined,
                            color: c.textMuted),
                        title: const Text('Galeriden ekle',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: _pick,
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading:
                            Icon(Icons.videocam_outlined, color: c.textMuted),
                        title: const Text('Fotoğraf çek',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: c.textMuted),
                        onTap: () => _pick(single: true),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.info_outline_rounded,
                            color: c.textMuted),
                        title: const Text('Gizlilik',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('Adres ve yüzleri gizle.',
                            style: TextStyle(color: c.textMuted, fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(
              key: const Key('photos-done'),
              onPressed: () => Navigator.of(context).pop(_photos),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              child: const Text('Tamamla'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _requestsNavBar(context),
    );
  }
}

/// Selected date + time window returned by [RequestScheduleScreen] (`046`).
class RequestScheduleChoice {
  const RequestScheduleChoice({
    required this.dayText,
    required this.daySummary,
    required this.fromText,
    required this.untilText,
    required this.slotLabel,
    required this.urgency,
  });

  final String dayText;
  final String daySummary;
  final String fromText;
  final String untilText;
  final String slotLabel;
  final String urgency;
}

/// 046: Tarih ve saat — 7-day strip and 3 radio time slots.
class RequestScheduleScreen extends StatefulWidget {
  const RequestScheduleScreen({super.key, this.initialDayIndex = 1});
  final int initialDayIndex;

  @override
  State<RequestScheduleScreen> createState() => _RequestScheduleScreenState();
}

class _RequestScheduleScreenState extends State<RequestScheduleScreen> {
  static const List<String> _weekdays = <String>[
    'Pzt',
    'Sal',
    'Çar',
    'Per',
    'Cum',
    'Cmt',
    'Paz',
  ];

  late int _dayIdx = widget.initialDayIndex.clamp(0, 6);
  int _slotIdx = 0;

  late final List<DateTime> _days = <DateTime>[
    for (int i = 0; i < 7; i++) DateTime.now().add(Duration(days: i)),
  ];

  static const List<({String label, String from, String until, String urgency})>
      _slots = <({String label, String from, String until, String urgency})>[
    (
      label: '10.00 – 14.00',
      from: '10:00',
      until: '14:00',
      urgency: 'Bu hafta',
    ),
    (
      label: '14.00 – 18.00',
      from: '14:00',
      until: '18:00',
      urgency: 'Bu hafta',
    ),
    (
      label: 'Saat konusunda esneğim',
      from: '09:00',
      until: '18:00',
      urgency: 'Esnek',
    ),
  ];

  void _confirm() {
    final DateTime d = _days[_dayIdx];
    final ({String label, String from, String until, String urgency}) slot =
        _slots[_slotIdx];
    final String dayText = visitDay(d);
    final String daySummary = _dayIdx == 1
        ? 'Yarın'
        : _dayIdx == 0
            ? 'Bugün'
            : '${d.day}.${d.month.toString().padLeft(2, '0')}';
    Navigator.of(context).pop(RequestScheduleChoice(
      dayText: dayText,
      daySummary: daySummary,
      fromText: slot.from,
      untilText: slot.until,
      slotLabel: slot.label,
      urgency: slot.urgency,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Tarih ve saat',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          _infoAction(context,
              'Ustanın son teklifiyle birlikte kesin zaman yeniden gösterilir.'),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: <Widget>[
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 14),
                    child: Row(
                      children: <Widget>[
                        for (int i = 0; i < _days.length; i++)
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(24),
                              onTap: () => setState(() => _dayIdx = i),
                              child: Column(
                                children: <Widget>[
                                  Text(
                                    _weekdays[(_days[i].weekday - 1) % 7],
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _dayIdx == i
                                          ? c.cta
                                          : Colors.transparent,
                                    ),
                                    child: Text(
                                      '${_days[i].day}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: _dayIdx == i
                                            ? c.onCta
                                            : c.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  '${_dayIdx == 1 ? 'Yarın' : _dayIdx == 0 ? 'Bugün' : visitDay(_days[_dayIdx])} için uygun bir zaman aralığı seç.',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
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
                      for (int i = 0; i < _slots.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: c.borderSubtle,
                          ),
                        InkWell(
                          onTap: () => setState(() => _slotIdx = i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 18),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _slotIdx == i
                                        ? const Color(0xFF166534)
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: _slotIdx == i
                                          ? const Color(0xFF166534)
                                          : c.borderSubtle,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: _slotIdx == i
                                      ? const Icon(Icons.check,
                                          size: 15, color: Colors.white)
                                      : null,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    _slots[i].label,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(
              key: const Key('schedule-confirm'),
              onPressed: _confirm,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              child: const Text('Zamanı seç'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _requestsNavBar(context),
    );
  }
}

/// 047: Talebini kontrol et — scope, visibility and 0 TL fee summary before submit.
class RequestReviewScreen extends ConsumerStatefulWidget {
  const RequestReviewScreen({
    super.key,
    required this.summaryTitle,
    required this.areaLabel,
    required this.scheduleLabel,
    required this.visibilityTitle,
    required this.visibilitySubtitle,
    required this.onSubmit,
    this.posterUrl,
  });

  final String summaryTitle;
  final String areaLabel;
  final String scheduleLabel;
  final String visibilityTitle;
  final String visibilitySubtitle;
  final String? posterUrl;
  final Future<void> Function() onSubmit;

  @override
  ConsumerState<RequestReviewScreen> createState() =>
      _RequestReviewScreenState();
}

class _RequestReviewScreenState extends ConsumerState<RequestReviewScreen> {
  bool _busy = false;

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSubmit();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool localSample = ref.watch(localSampleMediaProvider);
    final String? effectivePoster =
        (widget.posterUrl != null && widget.posterUrl!.isNotEmpty)
            ? widget.posterUrl
            : (localSample ? 'assets/brand/ustanomi_sample_dolap.png' : null);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Talebini kontrol et',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          _infoAction(context,
              'Göndermeden önce kapsam, görünürlük ve ücret teyit edilir.'),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: <Widget>[
                if (effectivePoster != null) ...<Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      height: 170,
                      width: double.infinity,
                      child: PosterImage(
                        url: effectivePoster,
                        fallback: const ColoredBox(color: Color(0xFFE7DFD2)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  widget.summaryTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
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
                        leading: Icon(Icons.location_on_outlined,
                            color: c.textMuted),
                        title: Text(widget.areaLabel,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading:
                            Icon(Icons.access_time_rounded, color: c.textMuted),
                        title: Text(widget.scheduleLabel,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.person_outline_rounded,
                            color: c.textMuted),
                        title: Text(widget.visibilityTitle,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(widget.visibilitySubtitle,
                            style: TextStyle(color: c.textMuted, fontSize: 13)),
                      ),
                      Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: c.borderSubtle),
                      ListTile(
                        leading: Icon(Icons.credit_card_outlined,
                            color: c.textMuted),
                        title: const Text('Talep ücreti',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('0 TL',
                            style: TextStyle(color: c.textMuted, fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(
              key: const Key('request-review-submit'),
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              child: _busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: c.onCta),
                    )
                  : const Text('Ücretsiz gönder'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _requestsNavBar(context),
    );
  }
}

/// 048: Yanıt bekleniyor — confirmation of private/open request dispatch without auto-forwarding.
class RequestWaitingScreen extends StatelessWidget {
  const RequestWaitingScreen({
    super.key,
    required this.lead,
    this.targetProName,
    this.targetProAvatar,
  });

  final Lead lead;
  final String? targetProName;
  final String? targetProAvatar;

  String get _resolvedProName {
    if (targetProName != null && targetProName!.trim().isNotEmpty) {
      return targetProName!.trim();
    }
    final String h = (lead.targetProHandle ?? '').trim();
    if (h == 'emre.marangoz' || lead.targetProUserId == 101) {
      return 'Emre Yılmaz';
    }
    return h.isNotEmpty ? '@$h' : 'Seçilen usta';
  }

  String? get _resolvedAvatar {
    if (targetProAvatar != null && targetProAvatar!.isNotEmpty) {
      return targetProAvatar;
    }
    if (lead.targetProHandle == 'emre.marangoz' ||
        lead.targetProUserId == 101) {
      return 'assets/brand/ustanomi_hero_marangoz.png';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool direct = lead.isTargeted;
    final String proName = _resolvedProName;
    final String? avatar = _resolvedAvatar;
    final GoRouter? router = GoRouter.maybeOf(context);

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: backOrHome(context),
        title: const Text('Yanıt bekleniyor',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: <Widget>[
          _infoAction(context,
              'Teklif gelmediğinde otomatik olarak başka kişilere yönlendirme yapılmaz.'),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              children: <Widget>[
                Center(
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE3F3EA),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 36,
                      color: Color(0xFF166534),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  direct
                      ? 'Özel talebin $proName’a ulaştı.'
                      : 'Talebin ${lead.city} bölgesindeki ustalara iletildi.',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: c.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: <Widget>[
                      if (direct) ...<Widget>[
                        ListTile(
                          leading: CircleAvatar(
                            radius: 22,
                            backgroundColor: c.bgElevated,
                            child: avatar != null
                                ? ClipOval(
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: PosterImage(
                                        url: avatar,
                                        alignment: Alignment.topCenter,
                                      ),
                                    ),
                                  )
                                : Text(
                                    proName.characters.first,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: c.textPrimary),
                                  ),
                          ),
                          title: Text(proName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('Yalnız bu usta görebilir',
                              style:
                                  TextStyle(color: c.textMuted, fontSize: 13)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: (lead.targetProHandle ?? '').isNotEmpty
                              ? () =>
                                  context.push('/pro/${lead.targetProHandle!}')
                              : null,
                        ),
                        Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: c.borderSubtle),
                        ListTile(
                          leading: Icon(Icons.chat_bubble_outline_rounded,
                              color: c.textMuted),
                          title: const Text('Mesaj gönder',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: (lead.targetProUserId ?? 0) > 0
                              ? () => context
                                  .push('/messages/new/${lead.targetProUserId}')
                              : null,
                        ),
                        Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: c.borderSubtle),
                        ListTile(
                          key: const Key('waiting-general-option'),
                          leading:
                              Icon(Icons.create_outlined, color: c.textMuted),
                          title: const Text('Genel talebe dönüştür',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: () async {
                            final bool? createGeneral = await showDialog<bool>(
                              context: context,
                              useRootNavigator: true,
                              builder: (BuildContext ctx) => AlertDialog(
                                title: const Text('Özel talep korunur'),
                                content: Text(
                                  'Özel talebin yalnızca $proName için açık kalır ve otomatik olarak başka ustaya açılmaz. Bölgedeki ustalardan da fiyat almak istersen yeni genel talep oluşturabilirsin.',
                                ),
                                actions: <Widget>[
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Vazgeç'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('Genel talep aç'),
                                  ),
                                ],
                              ),
                            );
                            if (createGeneral == true && context.mounted) {
                              context.push('/requests/new');
                            }
                          },
                        ),
                      ] else ...<Widget>[
                        ListTile(
                          leading: Icon(Icons.people_outline_rounded,
                              color: c.textMuted),
                          title: const Text('Uygun ustalar',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${lead.city} · Bölgeye açık talep',
                              style:
                                  TextStyle(color: c.textMuted, fontSize: 13)),
                        ),
                        Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: c.borderSubtle),
                        ListTile(
                          leading: Icon(Icons.hourglass_top_rounded,
                              color: c.textMuted),
                          title: const Text('Durum',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(lead.stateLabel,
                              style:
                                  TextStyle(color: c.textMuted, fontSize: 13)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(
              key: const Key('waiting-view-request'),
              onPressed: () {
                if (router != null) {
                  router.go('/requests');
                } else {
                  Navigator.of(context).maybePop(lead);
                }
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              child: const Text('Talebimi gör'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _requestsNavBar(context),
    );
  }
}
