import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/profession_picker.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'lead_models.dart';
import 'lead_schedule_fields.dart';
import 'lead_photo_strip.dart';
import 'leads_repository.dart';

/// New service request: category, title, details, city, urgency and up to
/// five photos, uploaded one by one once the lead exists. With
/// [targetProUserId] the request is a direct hire ("Teklif al" on a video or
/// a pro profile): it is addressed to that pro alone and says so in a chip.
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen({
    super.key,
    this.initialTitle,
    this.initialCategory,
    this.initialCity,
    this.targetProUserId,
    this.targetProHandle,
    this.sourceTalentPostId,
    this.onCreated,
  });

  final String? initialTitle;
  final String? initialCategory;

  /// Prefilled city when it is one of [kLeadCities] (the pro's city).
  final String? initialCity;

  /// Direct hire target; null for an ordinary open request.
  final int? targetProUserId;
  final String? targetProHandle;
  final int? sourceTalentPostId;
  final void Function(Lead lead)? onCreated;

  bool get isDirect => targetProUserId != null && targetProUserId! > 0;

  /// Chip text: "Bu talep @handle ustaya gidecek".
  static String directChipLabel(String? handle) {
    final String h = (handle ?? '').trim().replaceFirst('@', '');
    return h.isEmpty
        ? 'Bu talep seçtiğin uzmana gidecek'
        : 'Bu talep @$h hesabına gidecek';
  }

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
  late String _city = kLeadCities.contains(widget.initialCity)
      ? widget.initialCity!
      : kLeadCities.first;
  final ScrollController _formScroll = ScrollController();
  final ScheduleInputs _schedule = ScheduleInputs();
  String _urgency = kLeadUrgencies[1];
  Map<String, String> _errors = const <String, String>{};
  String? _submitError;
  bool _busy = false;
  List<String> _photos = const <String>[];

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _formScroll.dispose();
    _schedule.dispose();
    super.dispose();
  }

  /// One key per form visit: retries of the same submit stay one lead.
  late final String _requestId =
      'l${DateTime.now().microsecondsSinceEpoch}${identityHashCode(this)}';

  LeadDraft get _draft => LeadDraft(
        clientRequestId: _requestId,
        serviceTitle: _title.text,
        category: _category,
        city: _city,
        district: _schedule.district.text.trim(),
        privateAddress: _schedule.address.text.trim(),
        slotStart: visitEpoch(_schedule.day.text, _schedule.from.text),
        slotEnd: visitEpoch(
            _schedule.endDay.text.trim().isEmpty
                ? _schedule.day.text
                : _schedule.endDay.text,
            _schedule.until.text),
        serviceLocation: _schedule.serviceLocation,
        visitKind: _schedule.visitKind,
        budgetKurus: parseBudget(_schedule.budget.text),
        details: _details.text,
        urgency: _urgency,
        targetProUserId: widget.isDirect ? widget.targetProUserId : null,
        targetProHandle: widget.isDirect ? widget.targetProHandle : null,
        sourceTalentPostId: widget.isDirect ? widget.sourceTalentPostId : null,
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
    if (errors.isNotEmpty) {
      FocusScope.of(context).unfocus();
      if (errors.containsKey('category') ||
          errors.containsKey('title') ||
          errors.containsKey('details')) {
        _formScroll.jumpTo(0);
      }
      return;
    }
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
          backgroundColor: context.colors.bgPrimary),
      body: SafeArea(
        child: ListView(
          controller: _formScroll,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: <Widget>[
            if (widget.isDirect) ...<Widget>[
              _DirectHireChip(
                  label: RequestFormScreen.directChipLabel(
                      widget.targetProHandle)),
              const SizedBox(height: 16),
            ],
            Text('Kategori', style: t.titleSmall),
            const SizedBox(height: 8),
            ProfessionPicker(
              value: _category,
              onChanged: (String c) => setState(() => _category = c),
            ),
            if (_errors['category'] != null) _FieldError(_errors['category']!),
            const SizedBox(height: 20),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 180,
              decoration: InputDecoration(
                labelText: 'Başlık',
                hintText: 'Örn. Özel ölçü mutfak yaptırma',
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
              onSelected: (String? c) => setState(() {
                if (c != null && c != _city) {
                  _city = c;
                  _schedule.district.clear();
                }
              }),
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
            Text(
              'Uzmanların doğru fiyat verebilmesi için 1-5 fotoğraf ekleyin.',
              style: TextStyle(color: context.colors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            LeadPhotoStrip(
              photos: _photos,
              onAdd: _busy ? null : _addPhotos,
              onRemove: _busy ? null : _removePhoto,
            ),
            const SizedBox(height: 16),
            LeadScheduleFields(
                fields: _schedule,
                city: _city,
                errors: _errors,
                direct: widget.isDirect),
            if (_submitError != null) ...<Widget>[
              const SizedBox(height: 16),
              Semantics(liveRegion: true, child: _FieldError(_submitError!)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: context.colors.accentAmber,
                foregroundColor: context.colors.onAccent,
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              child: _busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: context.colors.onAccent))
                  : Text(widget.isDirect ? 'Uzmana gönder' : 'Talebi yayınla'),
            ),
            const SizedBox(height: 8),
            Text(
              widget.isDirect
                  ? 'Talebi yalnızca bu uzman görür. '
                      'Ödemen iş onaylanana kadar PayTR\'de bekler.'
                  : 'Ödemen iş onaylanana kadar PayTR\'de bekler.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Header chip of a direct-hire request: who the lead is addressed to.
class _DirectHireChip extends StatelessWidget {
  const _DirectHireChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.colors.accentAmber.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
            border: Border.all(
                color: context.colors.accentAmber.withValues(alpha: 0.5)),
          ),
          child: Row(children: <Widget>[
            Icon(Icons.assignment_ind_outlined,
                size: 18, color: context.colors.amberText),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.colors.amberText)),
            ),
          ]),
        ),
      );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text,
            style: TextStyle(color: context.colors.accentCoral, fontSize: 12)),
      );
}
