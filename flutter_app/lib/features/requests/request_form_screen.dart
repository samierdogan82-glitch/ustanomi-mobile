import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/nav.dart';
import '../../app/profession_picker.dart';
import '../../app/router.dart' show UstanomiShell;
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import '../feed/feed_models.dart';
import '../feed/feed_repository.dart' show FeedScope, feedProvider;
import '../feed/feed_screen.dart' show localSampleMediaProvider;
import '../feed/poster_image.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import '../social/pro_profile_screen.dart' show proProfileProvider;
import '../social/social_models.dart' show ProProfile;
import 'lead_models.dart';
import 'lead_schedule_fields.dart';
import 'leads_repository.dart';
import 'request_sub_screens.dart';

/// 043 (Emre’den teklif al) and 044 (Hizmet talebi oluştur).
/// Initial viewports follow the compact reference layouts while keeping all
/// editable inputs, private target locks, and `_draft.validate()` rules intact.
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen({
    super.key,
    this.initialTitle,
    this.initialCategory,
    this.initialCity,
    this.targetProUserId,
    this.targetProHandle,
    this.targetProName,
    this.targetProAvatarUrl,
    this.sourceTalentPostId,
    this.sourcePosterUrl,
    this.onCreated,
  });

  final String? initialTitle;
  final String? initialCategory;

  /// Prefilled city when it is one of [kLeadCities] (the pro's city).
  final String? initialCity;

  /// Direct hire target; null for an ordinary open request.
  final int? targetProUserId;
  final String? targetProHandle;
  final String? targetProName;
  final String? targetProAvatarUrl;
  final int? sourceTalentPostId;
  final String? sourcePosterUrl;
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
  final ScheduleInputs _schedule = ScheduleInputs();
  String _urgency = kLeadUrgencies[1];
  String _scheduleLabel = '';
  bool _areaTouched = false;
  Map<String, String> _errors = const <String, String>{};
  String? _submitError;
  bool _busy = false;
  bool _seededLocalSamples = false;
  List<String> _photos = const <String>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seededLocalSamples) {
      _seededLocalSamples = true;
      final bool localSample = ref.read(localSampleMediaProvider);
      if (localSample) {
        if (_photos.isEmpty) {
          _photos = const <String>[
            'assets/brand/ustanomi_sample_dolap.png',
            'assets/brand/ustanomi_hero_marangoz.png',
          ];
        }
        if (_category.isEmpty && widget.initialCategory == 'Marangoz') {
          _category = 'Mobilya Montaj';
        }
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _schedule.dispose();
    super.dispose();
  }

  bool _isDemoEmre(bool localSample) {
    if (!localSample) return false;
    final String h =
        (widget.targetProHandle ?? '').trim().replaceFirst('@', '');
    return h == 'emre.marangoz' || widget.targetProUserId == 101;
  }

  String _resolvedProName(bool localSample) {
    final String? n = widget.targetProName?.trim();
    if (n != null && n.isNotEmpty) return n;
    if (_isDemoEmre(localSample)) return 'Emre Yılmaz';
    final String h =
        (widget.targetProHandle ?? '').trim().replaceFirst('@', '');
    return h.isNotEmpty ? '@$h' : '';
  }

  String _proFirstName(bool localSample) {
    final String resolved = _resolvedProName(localSample).replaceFirst('@', '');
    if (resolved.isEmpty) return '';
    final List<String> parts = resolved.split(' ');
    return parts.isEmpty || parts.first.isEmpty ? '' : parts.first;
  }

  String? _resolvedPoster(bool localSample) {
    if (widget.sourcePosterUrl != null && widget.sourcePosterUrl!.isNotEmpty) {
      return widget.sourcePosterUrl;
    }
    if (_photos.isNotEmpty) return _photos.first;
    if (localSample) return 'assets/brand/ustanomi_sample_dolap.png';
    return null;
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

  Future<void> _openPhotosScreen() async {
    final List<String>? updated =
        await Navigator.of(context).push<List<String>>(
      MaterialPageRoute<List<String>>(
        builder: (_) => RequestPhotosScreen(initialPhotos: _photos),
      ),
    );
    if (mounted && updated != null) {
      setState(() => _photos = updated);
    }
  }

  Future<void> _openScheduleScreen() async {
    final RequestScheduleChoice? choice =
        await Navigator.of(context).push<RequestScheduleChoice>(
      MaterialPageRoute<RequestScheduleChoice>(
        builder: (_) => const RequestScheduleScreen(),
      ),
    );
    if (mounted && choice != null) {
      setState(() {
        _schedule.day.text = choice.dayText;
        _schedule.from.text = choice.fromText;
        _schedule.until.text = choice.untilText;
        _urgency = kLeadUrgencies.contains(choice.urgency)
            ? choice.urgency
            : kLeadUrgencies[1];
        _scheduleLabel = '${choice.daySummary}, ${choice.slotLabel}';
        _errors = Map<String, String>.of(_errors)..remove('slot');
      });
    }
  }

  Future<void> _openServiceSheet({required bool includeDetails}) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext modalCtx, StateSetter setModalState) {
          final UstanomiColors c = modalCtx.colors;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(modalCtx).height * 0.85,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.viewInsetsOf(modalCtx).bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              includeDetails
                                  ? 'Hizmet ve ayrıntılar'
                                  : 'Hizmet seçimi',
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 12),
                            Text('Kategori',
                                style: Theme.of(modalCtx).textTheme.titleSmall),
                            const SizedBox(height: 8),
                            ProfessionPicker(
                              value: _category,
                              onChanged: (String cat) {
                                setState(() {
                                  _category = cat;
                                  _errors = Map<String, String>.of(_errors)
                                    ..remove('category');
                                });
                                setModalState(() {});
                              },
                            ),
                            if (_errors['category'] != null)
                              _FieldError(_errors['category']!),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _title,
                              textCapitalization: TextCapitalization.sentences,
                              maxLength: 180,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Başlık',
                                hintText: 'Kısa iş başlığı',
                                errorText: _errors['title'],
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            if (includeDetails) ...<Widget>[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _details,
                                minLines: 3,
                                maxLines: 6,
                                maxLength: LeadDraft.maxDetails,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Ayrıntılar',
                                  hintText:
                                      'Ne yapılacak, ölçüler, malzeme, uygun saatler…',
                                  alignLabelWithHint: true,
                                  errorText: _errors['details'],
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('sheet-service-save'),
                      onPressed: () => Navigator.of(modalCtx).pop(),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Kaydet'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openAreaAndScheduleSheet(
      {required bool includeSchedule}) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext modalCtx, StateSetter setModalState) {
          final UstanomiColors c = modalCtx.colors;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(modalCtx).height * 0.85,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.viewInsetsOf(modalCtx).bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              includeSchedule
                                  ? 'Hizmet bölgesi ve randevu'
                                  : 'Hizmet bölgesi',
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 12),
                            DropdownMenu<String>(
                              initialSelection: _city,
                              label: const Text('Şehir'),
                              expandedInsets: EdgeInsets.zero,
                              dropdownMenuEntries: <DropdownMenuEntry<String>>[
                                for (final String city in kLeadCities)
                                  DropdownMenuEntry<String>(
                                      value: city, label: city),
                              ],
                              onSelected: (String? city) {
                                if (city != null && city != _city) {
                                  setState(() {
                                    _city = city;
                                    _schedule.district.clear();
                                  });
                                  setModalState(() {});
                                }
                              },
                            ),
                            if (includeSchedule) ...<Widget>[
                              const SizedBox(height: 16),
                              Text('Ne zaman?',
                                  style:
                                      Theme.of(modalCtx).textTheme.titleSmall),
                              const SizedBox(height: 8),
                              SegmentedButton<String>(
                                segments: <ButtonSegment<String>>[
                                  for (final String u in kLeadUrgencies)
                                    ButtonSegment<String>(
                                      value: u,
                                      label: Text(kUrgencyShortLabels[u] ?? u),
                                    ),
                                ],
                                selected: <String>{_urgency},
                                showSelectedIcon: false,
                                onSelectionChanged: (Set<String> s) {
                                  setState(() => _urgency = s.first);
                                  setModalState(() {});
                                },
                              ),
                            ],
                            const SizedBox(height: 16),
                            LeadScheduleFields(
                              fields: _schedule,
                              city: _city,
                              errors: _errors,
                              direct: widget.isDirect,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      key: const Key('sheet-area-save'),
                      onPressed: () => Navigator.of(modalCtx).pop(),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: c.cta,
                        foregroundColor: c.onCta,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Kaydet'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) {
      setState(() {
        _areaTouched = true;
        if (_schedule.from.text.trim().isNotEmpty &&
            _schedule.until.text.trim().isNotEmpty) {
          _scheduleLabel =
              '${_schedule.day.text.trim().isNotEmpty ? _schedule.day.text.trim() : 'Yarın'}, '
              '${_schedule.from.text.trim().replaceAll(':', '.')} – ${_schedule.until.text.trim().replaceAll(':', '.')}';
        }
      });
    }
  }

  Future<void> _openDetailsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext modalCtx) {
        final UstanomiColors c = modalCtx.colors;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.viewInsetsOf(modalCtx).bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'İşin ayrıntısı',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _details,
                  autofocus: true,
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
                FilledButton(
                  key: const Key('sheet-details-save'),
                  onPressed: () => Navigator.of(modalCtx).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Kaydet'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> _openBudgetSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.bgSurface,
      builder: (BuildContext modalCtx) {
        final UstanomiColors c = modalCtx.colors;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.viewInsetsOf(modalCtx).bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Bütçe · isteğe bağlı',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _schedule.budget,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Bütçe (isteğe bağlı)',
                    suffixText: 'TL',
                    hintText: '2500,00',
                    errorText: _errors['budget'],
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('sheet-budget-save'),
                  onPressed: () => Navigator.of(modalCtx).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: c.cta,
                    foregroundColor: c.onCta,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Kaydet'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> _openReviewScreen() async {
    final bool localSample = ref.read(localSampleMediaProvider);
    final Map<String, String> errors = _draft.validate();
    if (errors.isNotEmpty && !localSample) {
      setState(() {
        _errors = errors;
        _submitError = null;
      });
      return;
    }
    setState(() {
      _errors = const <String, String>{};
      _submitError = null;
    });
    final String summaryTitle = _details.text.trim().isNotEmpty
        ? _details.text.trim()
        : (_title.text.trim().isNotEmpty
            ? _title.text.trim()
            : (localSample ? 'Üç dolap kapağının montajı' : ''));
    final String dist = _schedule.district.text.trim();
    final String areaLabel = dist.isNotEmpty
        ? '$dist, $_city'
        : (localSample && _city == 'Konya' ? 'Selçuklu, Konya' : _city);
    final String resolvedPro = _resolvedProName(localSample);
    final String scheduleText = (_scheduleLabel.isNotEmpty
            ? _scheduleLabel
            : (localSample ? 'Yarın, 10.00 – 14.00' : ''))
        .replaceAll(', ', ' · ');
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext reviewCtx) => RequestReviewScreen(
          summaryTitle: summaryTitle,
          areaLabel: areaLabel,
          scheduleLabel: scheduleText,
          visibilityTitle: widget.isDirect
              ? (resolvedPro.isNotEmpty ? resolvedPro : 'Seçilen usta')
              : 'Uygun ustalar',
          visibilitySubtitle: widget.isDirect
              ? 'Yalnız bu usta görebilir'
              : 'Bölgeye açık talep',
          posterUrl: _resolvedPoster(localSample),
          onSubmit: () async {
            if (_draft.validate().isEmpty) {
              await _submit();
            } else if (localSample) {
              final Lead demoLead = Lead(
                leadId: DateTime.now().millisecond + 100,
                serviceTitle: _title.text.trim().isNotEmpty
                    ? _title.text.trim()
                    : 'Dolap montajı',
                category: _category.isNotEmpty ? _category : 'Mobilya Montaj',
                city: _city,
                district: dist.isNotEmpty ? dist : 'Selçuklu',
                details: summaryTitle,
                urgency: _urgency,
                state: 'OPEN_FOR_OFFERS',
                photos: _photos,
                targetProUserId:
                    widget.isDirect ? widget.targetProUserId : null,
                targetProHandle:
                    widget.isDirect ? widget.targetProHandle : null,
                sourceTalentPostId:
                    widget.isDirect ? widget.sourceTalentPostId : null,
              );
              if (!reviewCtx.mounted) return;
              await Navigator.of(reviewCtx).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => RequestWaitingScreen(
                    lead: demoLead,
                    targetProName: widget.isDirect && resolvedPro.isNotEmpty
                        ? resolvedPro
                        : null,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    final Map<String, String> errors = _draft.validate();
    setState(() {
      _errors = errors;
      _submitError = null;
    });
    if (errors.isNotEmpty) {
      FocusScope.of(context).unfocus();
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
      if (widget.onCreated != null) {
        widget.onCreated!(lead);
      } else {
        final String proName =
            _resolvedProName(ref.read(localSampleMediaProvider));
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => RequestWaitingScreen(
              lead: lead,
              targetProName:
                  widget.isDirect && proName.isNotEmpty ? proName : null,
            ),
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _submitError = e.message);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _submitError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  ({bool isVerified, String? trustedName, String? trustedAvatar})
      _resolveTrustedProData(bool localSample) {
    final int? targetId = widget.targetProUserId;
    if (targetId == null || targetId <= 0) {
      return (isVerified: false, trustedName: null, trustedAvatar: null);
    }

    final String cleanHandle = (widget.targetProHandle ?? '')
        .trim()
        .replaceFirst('@', '')
        .toLowerCase();

    final AsyncValue<ProProfile>? profileAsync = cleanHandle.isNotEmpty
        ? ref.watch(proProfileProvider(cleanHandle))
        : null;
    final ProProfile? loadedProfile = switch (profileAsync) {
      AsyncData<ProProfile>(:final ProProfile value) => value,
      _ => null,
    };

    if (loadedProfile != null) {
      final String profHandle =
          loadedProfile.handle.trim().replaceFirst('@', '').toLowerCase();
      if (loadedProfile.userId <= 0 ||
          loadedProfile.userId != targetId ||
          profHandle != cleanHandle) {
        // Profile handle belongs to another user or target changed: hide badge.
        return (isVerified: false, trustedName: null, trustedAvatar: null);
      }
    }

    final List<FeedVideo>? forYouItems =
        switch (ref.watch(feedProvider(FeedScope.forYou))) {
      AsyncData<List<FeedVideo>>(:final List<FeedVideo> value) => value,
      _ => null,
    };
    final List<FeedVideo>? followingItems =
        switch (ref.watch(feedProvider(FeedScope.following))) {
      AsyncData<List<FeedVideo>>(:final List<FeedVideo> value) => value,
      _ => null,
    };
    final List<FeedVideo> feedItems = <FeedVideo>[
      ...?forYouItems,
      ...?followingItems,
    ];

    FeedVideo? matchingPost;
    if (widget.sourceTalentPostId != null) {
      for (final FeedVideo v in feedItems) {
        if (int.tryParse(v.id) == widget.sourceTalentPostId) {
          final String vHandle =
              v.handle.trim().replaceFirst('@', '').toLowerCase();
          if (v.proUserId == null ||
              v.proUserId != targetId ||
              (cleanHandle.isNotEmpty &&
                  vHandle.isNotEmpty &&
                  vHandle != cleanHandle)) {
            // Post belongs to another target or identity changed: hide badge.
            return (isVerified: false, trustedName: null, trustedAvatar: null);
          }
          matchingPost = v;
          break;
        }
      }
    }

    final List<FeedVideo> proFeedItems = <FeedVideo>[];
    for (final FeedVideo v in feedItems) {
      if (v.proUserId != targetId) continue;
      final String vHandle =
          v.handle.trim().replaceFirst('@', '').toLowerCase();
      if (cleanHandle.isNotEmpty &&
          vHandle.isNotEmpty &&
          vHandle != cleanHandle) {
        // Target userId and handle conflict in trusted feed: hide badge.
        return (isVerified: false, trustedName: null, trustedAvatar: null);
      }
      proFeedItems.add(v);
    }

    if (loadedProfile != null) {
      final bool verified = loadedProfile.isVerifiedPro &&
          (matchingPost == null || matchingPost.verifiedKyc);
      return (
        isVerified: verified,
        trustedName: loadedProfile.displayName.trim().isNotEmpty
            ? loadedProfile.displayName.trim()
            : null,
        trustedAvatar: (loadedProfile.avatarUrl ?? '').trim().isNotEmpty
            ? loadedProfile.avatarUrl!.trim()
            : null,
      );
    }

    if (matchingPost != null) {
      return (
        isVerified: matchingPost.verifiedKyc,
        trustedName: matchingPost.proName.trim().isNotEmpty
            ? matchingPost.proName.trim()
            : null,
        trustedAvatar: null,
      );
    }

    if (proFeedItems.isNotEmpty) {
      final bool allVerified =
          proFeedItems.every((FeedVideo v) => v.verifiedKyc);
      final String firstName = proFeedItems.first.proName.trim();
      return (
        isVerified: allVerified,
        trustedName: firstName.isNotEmpty ? firstName : null,
        trustedAvatar: null,
      );
    }

    if (_isDemoEmre(localSample)) {
      return (
        isVerified: true,
        trustedName: null,
        trustedAvatar: 'assets/brand/ustanomi_hero_marangoz.png',
      );
    }

    return (isVerified: false, trustedName: null, trustedAvatar: null);
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final GoRouter? router = GoRouter.maybeOf(context);
    final bool localSample = ref.watch(localSampleMediaProvider);
    final bool isDemoEmre = _isDemoEmre(localSample);
    final ({
      bool isVerified,
      String? trustedName,
      String? trustedAvatar
    }) trustedPro = widget.isDirect
        ? _resolveTrustedProData(localSample)
        : (isVerified: false, trustedName: null, trustedAvatar: null);
    final String? poster = _resolvedPoster(localSample);
    final String fallbackProName = _resolvedProName(localSample);
    final String proName =
        fallbackProName.isNotEmpty && !fallbackProName.startsWith('@')
            ? fallbackProName
            : (trustedPro.trustedName ?? fallbackProName);
    final String firstProName = proName.replaceFirst('@', '').trim().isNotEmpty
        ? proName.replaceFirst('@', '').trim().split(' ').first
        : _proFirstName(localSample);
    final String displayProName = proName.isNotEmpty ? proName : 'Seçilen usta';
    final bool isVerifiedPro = trustedPro.isVerified;
    final String? proAvatar =
        (widget.targetProAvatarUrl ?? '').trim().isNotEmpty
            ? widget.targetProAvatarUrl!.trim()
            : trustedPro.trustedAvatar;
    final String proCatDisplay = _category.isNotEmpty
        ? _category
        : ((widget.initialCategory ?? '').trim().isNotEmpty
            ? widget.initialCategory!.trim()
            : (isDemoEmre ? 'Marangoz' : ''));
    final List<String> proSubParts = <String>[
      if (proCatDisplay.isNotEmpty) proCatDisplay,
      if (isVerifiedPro) 'Kimlik doğrulandı',
    ];
    final String? proSubtitle =
        proSubParts.isEmpty ? null : proSubParts.join(' · ');
    final String areaDisplay = _schedule.district.text.trim().isNotEmpty
        ? '${_schedule.district.text.trim()}, $_city'
        : (localSample && _city == 'Konya'
            ? 'Selçuklu, Konya'
            : ((kLeadCities.contains(widget.initialCity) || _areaTouched)
                ? _city
                : ''));
    final String serviceTitleDisplay = _title.text.trim().isNotEmpty
        ? _title.text.trim()
        : (_category.isNotEmpty
            ? _category
            : (localSample ? 'Dolap montajı' : ''));
    final String detailsDisplay = _details.text.trim().isNotEmpty
        ? _details.text.trim()
        : (localSample
            ? (widget.isDirect
                ? 'Mutfak dolabının kapakları değişecek'
                : 'Üç dolap kapağı takılacak.')
            : '');
    final String scheduleDisplay = _scheduleLabel.isNotEmpty
        ? _scheduleLabel
        : (localSample ? 'Yarın, 10.00 – 14.00' : '');
    final String directPhotosLabel = _photos.isEmpty
        ? (localSample ? '0 fotoğraf eklendi' : 'Fotoğraf ekle')
        : (localSample && _photos.length == 2
            ? 'İki fotoğraf eklendi'
            : '${_photos.length} fotoğraf eklendi');
    final String generalPhotosDisplay = _photos.isEmpty
        ? (localSample ? '0 fotoğraf' : '')
        : (localSample &&
                _photos.length == 2 &&
                _photos.first == 'assets/brand/ustanomi_sample_dolap.png'
            ? '2 fotoğraf'
            : '${_photos.length} fotoğraf eklendi');
    final int? parsedBudget = parseBudget(_schedule.budget.text);
    final String budgetDisplay = (parsedBudget != null && parsedBudget > 0)
        ? UstanomiDomain.formatMoneyFromKurus(parsedBudget)
        : (localSample ? '2.000 – 3.000 TL' : '');
    final String privacyText = proName.isNotEmpty
        ? 'Bu talebi yalnız $proName görebilir.'
        : 'Bu talebi yalnız seçtiğiniz usta görebilir.';

    Widget divider() => Divider(
          height: 1,
          indent: 16,
          endIndent: 16,
          color: c.borderSubtle,
        );

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        leading: backOrHome(context),
        title: Text(
          widget.isDirect
              ? (firstProName.isNotEmpty
                  ? '$firstProName’den teklif al'
                  : 'Teklif al')
              : 'Hizmet talebi oluştur',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: c.bgPrimary,
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: Icon(Icons.info_outline_rounded, color: c.textPrimary),
            onPressed: () {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(
                    widget.isDirect
                        ? 'Kaynak video, kategori ve hedef usta talebe eklenir. Başka ustaya açılmaz.'
                        : 'Genel talep uygun ustalara gider. Kesin adres paylaşılmaz.',
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                if (widget.isDirect) ...<Widget>[
                  if (poster != null) ...<Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        height: 176,
                        width: double.infinity,
                        child: PosterImage(
                          url: poster,
                          fallback: const ColoredBox(color: Color(0xFFE7DFD2)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Semantics(
                    label:
                        '${RequestFormScreen.directChipLabel(widget.targetProHandle)}. '
                        '$privacyText',
                    child: Text(
                      privacyText,
                      key: const Key('direct-privacy-notice'),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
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
                            radius: 22,
                            backgroundColor: c.bgElevated,
                            child: proAvatar != null
                                ? ClipOval(
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: PosterImage(
                                        url: proAvatar,
                                        alignment: Alignment.topCenter,
                                      ),
                                    ),
                                  )
                                : (proName.isNotEmpty
                                    ? Text(
                                        proName
                                            .replaceFirst('@', '')
                                            .characters
                                            .first
                                            .toUpperCase(),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: c.textPrimary,
                                        ),
                                      )
                                    : Icon(Icons.person_outline_rounded,
                                        color: c.textMuted)),
                          ),
                          title: Text(displayProName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: proSubtitle == null
                              ? null
                              : Text(
                                  proSubtitle,
                                  style: TextStyle(
                                      color: c.textMuted, fontSize: 13),
                                ),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: c.textMuted),
                          onTap: (widget.targetProHandle ?? '').isNotEmpty &&
                                  router != null
                              ? () => context.push(
                                  '/pro/${widget.targetProHandle!.replaceFirst('@', '')}')
                              : null,
                        ),
                        divider(),
                        ListTile(
                          key: const Key('direct-service-row'),
                          leading:
                              Icon(Icons.build_outlined, color: c.textMuted),
                          title: Text(
                            serviceTitleDisplay.isNotEmpty
                                ? serviceTitleDisplay
                                : 'Hizmet ve ayrıntılar',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: detailsDisplay.isEmpty
                              ? null
                              : Text(
                                  detailsDisplay,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: c.textMuted, fontSize: 13),
                                ),
                          onTap: () => _openServiceSheet(includeDetails: true),
                        ),
                        divider(),
                        ListTile(
                          key: const Key('direct-area-row'),
                          leading: Icon(Icons.location_on_outlined,
                              color: c.textMuted),
                          title: Text(
                              areaDisplay.isNotEmpty
                                  ? areaDisplay
                                  : 'Hizmet bölgesi',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          onTap: () =>
                              _openAreaAndScheduleSheet(includeSchedule: true),
                        ),
                        divider(),
                        ListTile(
                          key: const Key('direct-photos-row'),
                          leading: Icon(Icons.photo_library_outlined,
                              color: c.textMuted),
                          title: Text(directPhotosLabel,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          onTap: _openPhotosScreen,
                        ),
                      ],
                    ),
                  ),
                ] else ...<Widget>[
                  Text(
                    'Bölgedeki uygun ustalardan teklif al.',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _CompactRowCard(
                    key: const Key('general-service-tile'),
                    icon: Icons.build_outlined,
                    label: 'Hizmet',
                    value: serviceTitleDisplay,
                    hasError: _errors.containsKey('category') ||
                        _errors.containsKey('title'),
                    onTap: () => _openServiceSheet(includeDetails: false),
                  ),
                  const SizedBox(height: 10),
                  _CompactRowCard(
                    key: const Key('general-area-tile'),
                    icon: Icons.location_on_outlined,
                    label: 'Hizmet bölgesi',
                    value: areaDisplay,
                    hasError: _errors.containsKey('district') ||
                        _errors.containsKey('address'),
                    onTap: () =>
                        _openAreaAndScheduleSheet(includeSchedule: false),
                  ),
                  const SizedBox(height: 10),
                  _CompactRowCard(
                    key: const Key('general-schedule-tile'),
                    icon: Icons.access_time_rounded,
                    label: 'Ne zaman?',
                    value: scheduleDisplay,
                    hasError: _errors.containsKey('slot'),
                    onTap: _openScheduleScreen,
                  ),
                  const SizedBox(height: 10),
                  _CompactRowCard(
                    key: const Key('general-details-tile'),
                    icon: Icons.create_outlined,
                    label: 'İşin ayrıntısı',
                    value: detailsDisplay,
                    showChevron: false,
                    hasError: _errors.containsKey('details'),
                    onTap: _openDetailsSheet,
                  ),
                  const SizedBox(height: 10),
                  _CompactRowCard(
                    key: const Key('general-photos-tile'),
                    icon: Icons.photo_library_outlined,
                    label: 'İşin fotoğrafları',
                    value: generalPhotosDisplay,
                    onTap: _openPhotosScreen,
                  ),
                  const SizedBox(height: 10),
                  _CompactRowCard(
                    key: const Key('general-budget-tile'),
                    icon: Icons.credit_card_outlined,
                    label: 'Bütçe · isteğe bağlı',
                    value: budgetDisplay,
                    showChevron: false,
                    hasError: _errors.containsKey('budget'),
                    onTap: _openBudgetSheet,
                  ),
                ],
                if (_errors.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  for (final String msg in _errors.values) _FieldError(msg),
                ],
                if (_submitError != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Semantics(
                      liveRegion: true, child: _FieldError(_submitError!)),
                ],
              ],
            ),
          ),
          Container(
            color: c.bgPrimary,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: FilledButton(
              key: Key(
                  widget.isDirect ? 'direct-submit-cta' : 'request-review-cta'),
              onPressed: _busy
                  ? null
                  : (widget.isDirect ? _submit : _openReviewScreen),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              child: _busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: c.onCta))
                  : Text(widget.isDirect ? 'Talebi gönder' : 'Talebi incele'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: router == null
          ? null
          : FloatingNavBar(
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
            ),
    );
  }
}

class _CompactRowCard extends StatelessWidget {
  const _CompactRowCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.showChevron = true,
    this.hasError = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Material(
      color: c.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: hasError ? c.accentCoral : c.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        onTap: onTap,
        leading: Icon(icon, color: c.textMuted, size: 22),
        title: Text(
          label,
          style: value.trim().isEmpty
              ? TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                )
              : TextStyle(color: c.textMuted, fontSize: 12),
        ),
        subtitle: value.trim().isEmpty
            ? null
            : Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
        trailing: (onTap != null && showChevron)
            ? Icon(Icons.chevron_right_rounded, color: c.textMuted)
            : null,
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
            style: TextStyle(color: context.colors.accentCoral, fontSize: 12)),
      );
}
