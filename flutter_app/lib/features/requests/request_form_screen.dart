import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'lead_models.dart';
import 'lead_photo_strip.dart';
import 'leads_repository.dart';

/// New service request: category, title, details, city, urgency and up to
/// five photos, uploaded one by one once the lead exists.
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen(
      {super.key, this.initialTitle, this.initialCategory, this.onCreated});

  final String? initialTitle;
  final String? initialCategory;
  final void Function(Lead lead)? onCreated;

  @override
  ConsumerState<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends ConsumerState<RequestFormScreen> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initialTitle);
  final TextEditingController _details = TextEditingController();
  late String _category = kLeadCategories.contains(widget.initialCategory)
      ? widget.initialCategory!
      : '';
  String _city = kLeadCities.first;
  String _urgency = kLeadUrgencies[1];
  Map<String, String> _errors = const <String, String>{};
  String? _submitError;
  bool _busy = false;
  List<String> _photos = const <String>[];

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  LeadDraft get _draft => LeadDraft(
        serviceTitle: _title.text,
        category: _category,
        city: _city,
        details: _details.text,
        urgency: _urgency,
      );

  Future<void> _addPhotos() async {
    final int remaining = Lead.maxPhotos - _photos.length;
    if (remaining <= 0 || _busy) return;
    List<String> picked;
    try {
      picked = await ref.read(leadPhotoPickerProvider)(remaining);
    } on PlatformException {
      picked = const <String>[];
    }
    if (!mounted || picked.isEmpty) return;
    setState(() => _photos = <String>[..._photos, ...picked]
        .take(Lead.maxPhotos)
        .toList(growable: false));
  }

  void _removePhoto(int i) =>
      setState(() => _photos = <String>[..._photos]..removeAt(i));

  Future<void> _submit() async {
    if (_busy) return;
    final Map<String, String> errors = _draft.validate();
    setState(() {
      _errors = errors;
      _submitError = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _busy = true);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    try {
      final LeadsController leads = ref.read(leadsProvider.notifier);
      Lead lead = await leads.create(_draft);
      if (_photos.isNotEmpty) {
        // The lead exists now; a failed photo must not lose it.
        try {
          await leads.addPhotos(lead.leadId, _photos);
        } on ApiException catch (e) {
          messenger?.showSnackBar(SnackBar(
              content: Text('Talep yayınlandı, fotoğraf yüklenemedi: '
                  '${e.message}')));
        }
        lead = ref
                .read(leadsProvider)
                .value
                ?.where((Lead l) => l.leadId == lead.leadId)
                .firstOrNull ??
            lead;
      }
      if (!mounted) return;
      widget.onCreated?.call(lead);
    } on ApiException catch (e) {
      if (mounted) setState(() => _submitError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
          leading: backOrHome(context),
          title: const Text('Yeni talep'),
          backgroundColor: UstanomiTokens.bgPrimary),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: <Widget>[
            Text('Kategori', style: t.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final String c in kLeadCategories)
                  ChoiceChip(
                    label: Text(c),
                    selected: _category == c,
                    onSelected: (_) => setState(() => _category = c),
                  ),
              ],
            ),
            if (_errors['category'] != null) _FieldError(_errors['category']!),
            const SizedBox(height: 20),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 180,
              decoration: InputDecoration(
                labelText: 'Başlık',
                hintText: 'Örn. Banyo bataryası değişimi',
                errorText: _errors['title'],
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _details,
              minLines: 4,
              maxLines: 8,
              maxLength: LeadDraft.maxDetails,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Ayrıntılar',
                hintText: 'Ne yapılacak, ölçüler, malzeme, uygun saatler…',
                alignLabelWithHint: true,
                errorText: _errors['details'],
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownMenu<String>(
              initialSelection: _city,
              label: const Text('Şehir'),
              expandedInsets: EdgeInsets.zero,
              dropdownMenuEntries: <DropdownMenuEntry<String>>[
                for (final String c in kLeadCities)
                  DropdownMenuEntry<String>(value: c, label: c),
              ],
              onSelected: (String? c) => setState(() => _city = c ?? _city),
            ),
            const SizedBox(height: 20),
            Text('Ne zaman?', style: t.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: <ButtonSegment<String>>[
                for (final String u in kLeadUrgencies)
                  ButtonSegment<String>(
                      value: u, label: Text(kUrgencyShortLabels[u] ?? u)),
              ],
              selected: <String>{_urgency},
              showSelectedIcon: false,
              onSelectionChanged: (Set<String> s) =>
                  setState(() => _urgency = s.first),
            ),
            const SizedBox(height: 20),
            Text('Fotoğraflar (${_photos.length}/${Lead.maxPhotos})',
                style: t.titleSmall),
            const SizedBox(height: 4),
            const Text(
              'Ustaların doğru fiyat verebilmesi için 1-5 fotoğraf ekleyin.',
              style: TextStyle(color: UstanomiTokens.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            LeadPhotoStrip(
              photos: _photos,
              onAdd: _busy ? null : _addPhotos,
              onRemove: _busy ? null : _removePhoto,
            ),
            if (_submitError != null) ...<Widget>[
              const SizedBox(height: 16),
              Semantics(liveRegion: true, child: _FieldError(_submitError!)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: UstanomiTokens.accentAmber,
                foregroundColor: UstanomiTokens.bgPrimary,
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: UstanomiTokens.bgPrimary))
                  : const Text('Talebi yayınla'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ödeme, iş onaylanana kadar güvenli havuzda tutulur.',
              textAlign: TextAlign.center,
              style: TextStyle(color: UstanomiTokens.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text,
            style: const TextStyle(
                color: UstanomiTokens.accentCoral, fontSize: 12)),
      );
}
