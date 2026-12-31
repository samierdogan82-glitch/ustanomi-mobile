import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../social/block_actions.dart';
import '../../core/network/api_client.dart';
import 'report_repository.dart';

/// UST 135–136. Closing returns to the content that opened the sheet.
Future<void> showReportSheet(
  BuildContext context, {
  required String targetType,
  required String targetId,
  String? successMessage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    useSafeArea: true,
    builder: (BuildContext context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Theme(
          data: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: _green),
              scaffoldBackgroundColor: Colors.white),
          child: ReportSheet(
              targetType: targetType,
              targetId: targetId,
              successMessage: successMessage)),
    ),
  );
}

const _green = Color(0xff176b50);
const _ink = Color(0xff201b16);
const _gold = Color(0xffffa923);

class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({
    super.key,
    required this.targetType,
    required this.targetId,
    this.successMessage,
  });

  final String targetType;
  final String targetId;
  final String? successMessage;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  String? _reason, _error;
  final _details = TextEditingController();
  final _number = TextEditingController();
  bool _busy = false, _track = false, _expanded = false, _blocked = false;
  Receipt? _receipt;
  ReportState? _state;

  @override
  void dispose() {
    _details.dispose();
    _number.dispose();
    super.dispose();
  }

  String get _note => _details.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  bool get _canSend =>
      _reason != null &&
      !_busy &&
      (_reason != 'OTHER' || _note.runes.length >= 5) &&
      _note.runes.length <= 500;

  Future<void> _run() async {
    if (_busy || (!_track && !_canSend)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _state = null;
    });
    try {
      final repo = ref.read(reportRepositoryProvider);
      if (_track) {
        final number = Receipt.normalize(_number.text);
        final result = await repo.lookup(number);
        if (mounted) {
          setState(() {
            _number.text = number;
            _state = result;
          });
        }
      } else {
        final receipt = await repo.report(
            targetType: widget.targetType,
            targetId: widget.targetId,
            reasonCode: _reason!,
            details: _note);
        if (!mounted) return;
        _details.clear();
        setState(() {
          _receipt = receipt;
          _number.text = receipt.number;
        });
      }
    } catch (e) {
      if (!mounted) return;
      final code = e is ApiException ? e.statusCode : null;
      setState(() => _error = switch (code) {
            401 || 403 => 'Oturumunu kontrol et ve tekrar dene.',
            429 => 'Çok fazla deneme yaptın. Biraz bekle.',
            404 =>
              _track ? 'Bildirim bulunamadı.' : 'Bu içerik artık mevcut değil.',
            400 => 'Bilgileri kontrol et.',
            _ => _track
                ? 'Durum alınamadı. Numarayı kontrol edip tekrar dene.'
                : 'Bildirim doğrulanamadı. Tekrar dene.',
          });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tracking(bool on) {
    setState(() {
      _track = on;
      _state = null;
      _error = null;
      _number.text = _receipt?.number ?? '';
    });
  }

  Widget _button(String label, VoidCallback? action) => FilledButton(
      onPressed: _busy ? null : action,
      style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: _gold,
          foregroundColor: _ink,
          textStyle: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(fontSize: 17, fontWeight: FontWeight.bold)),
      child: _busy
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                  semanticsLabel: 'İşleniyor', strokeWidth: 2, color: _ink))
          : Text(label));

  Widget _heading(String title) => Semantics(
      header: true,
      liveRegion: true,
      child: Text(title,
          style: const TextStyle(
              color: _ink, fontSize: 24, fontWeight: FontWeight.w800)));

  List<Widget> _form() => [
        _heading('Bildir'),
        const SizedBox(height: 10),
        const Text('Bu içeriği neden bildiriyorsun?',
            style: TextStyle(color: Color(0xff70675d), fontSize: 16)),
        RadioGroup<String>(
          groupValue: _reason,
          onChanged: (v) => setState(() {
            _reason = v;
            if (v == 'OTHER') _expanded = true;
          }),
          child: Column(children: [
            for (final option in kReportReasons.entries) ...[
              RadioListTile<String>(
                value: option.key,
                activeColor: _green,
                title: Text(option.value),
                contentPadding: EdgeInsets.zero,
              ),
              const Divider(height: 1),
            ],
          ]),
        ),
        if (!_expanded)
          TextButton.icon(
              onPressed: () => setState(() => _expanded = true),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Açıklama ekle'))
        else
          TextField(
              controller: _details,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                  labelText: 'Açıklama',
                  helperMaxLines: 3,
                  helperText: _reason == 'OTHER'
                      ? 'En az 5 karakter yaz. Kişisel bilgi paylaşma.'
                      : 'Kişisel bilgi paylaşma.')),
        const Text('İade veya iş itirazı için iş kaydından destek al.'),
        if (_error != null) _alert(_error!),
        const SizedBox(height: 12),
        _button('Şikâyet et', _canSend ? _run : null),
        TextButton(
            onPressed: () => _tracking(true),
            child: const Text('Bildirim numarasıyla takip et')),
      ];

  Widget _alert(String message) => Semantics(
      liveRegion: true,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child:
              Text(message, style: const TextStyle(color: Color(0xffa32518)))));

  List<Widget> _lookup() => [
        _heading('Bildirim takibi'),
        const SizedBox(height: 16),
        TextField(
            controller: _number,
            maxLength: 19,
            decoration: const InputDecoration(
                labelText: 'Bildirim numarası', hintText: 'BG-104'),
            onChanged: (_) => setState(() {
                  _state = null;
                  _error = null;
                })),
        if (_state != null)
          Semantics(liveRegion: true, child: Text(_state!.label)),
        if (_error != null) _alert(_error!),
        _button('Durumu sorgula', _number.text.trim().isEmpty ? null : _run),
        TextButton(
            onPressed: () => _tracking(false), child: const Text('Geri')),
      ];

  List<Widget> _confirmation(Receipt receipt) {
    final id = int.tryParse(widget.targetId);
    return [
      _heading(receipt.demo ? 'Örnek bildirim' : 'Bildirimin alındı'),
      const SizedBox(height: 32),
      const CircleAvatar(
          radius: 46,
          backgroundColor: Color(0xffe2f4e9),
          child: Icon(Icons.check, size: 46, color: _green)),
      const SizedBox(height: 24),
      if (!receipt.demo && widget.successMessage != null)
        Text(widget.successMessage!),
      SelectableText('Kayıt ${receipt.number}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
      if (receipt.demo)
        const Text('Demo kaydı. Moderasyon ekibine gönderilmedi.')
      else
        Text(receipt.duplicate
            ? 'Bu içerik için mevcut bildirimin inceleniyor.'
            : 'İnceleme sırasına eklendi.'),
      const Text('Takip etmek için numarayı sakla.'),
      const SizedBox(height: 16),
      DecoratedBox(
          decoration: BoxDecoration(
              border: Border.all(color: const Color(0xffe9ded2)),
              borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            if (!receipt.demo &&
                widget.targetType == 'PROFILE' &&
                id != null &&
                id > 0) ...[
              ListTile(
                  textColor: const Color(0xffb22b16),
                  iconColor: const Color(0xffb22b16),
                  minVerticalPadding: 20,
                  leading: const Icon(Icons.block),
                  title: Text(
                      _blocked ? 'Hesap engellendi' : 'Kullanıcıyı engelle'),
                  onTap: _blocked
                      ? null
                      : () async {
                          final result = await confirmAndBlock(context, ref,
                              userId: id, displayName: 'Bu hesap');
                          if (mounted && result) {
                            setState(() => _blocked = true);
                          }
                        }),
              const Divider(height: 1, indent: 16, endIndent: 16),
            ],
            ListTile(
                minVerticalPadding: 20,
                leading: const Icon(Icons.chat_bubble_outline),
                title: const Text('Bildirim kaydım'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _tracking(true)),
          ])),
      const SizedBox(height: 16),
      _button(widget.targetType == 'TALENT_POST' ? 'Akışa dön' : 'Geri dön',
          () => Navigator.of(context).pop()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    return SafeArea(
        top: false,
        child: SingleChildScrollView(
          key: ValueKey((_track, receipt?.number)),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: AbsorbPointer(
              absorbing: _busy,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ref.watch(reportRepositoryProvider)
                          is DemoReportRepository &&
                      (_track || receipt == null))
                    const Text('Demo • Gerçek bildirim gönderilmez.'),
                  ...(_track
                      ? _lookup()
                      : receipt == null
                          ? _form()
                          : _confirmation(receipt)),
                ],
              )),
        ));
  }
}
