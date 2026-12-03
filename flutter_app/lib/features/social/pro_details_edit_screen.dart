import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import 'pro_details.dart';

const String kProDetailsPath = '/profile/pro-details';

/// Profile entry for pros.
class ProDetailsTile extends StatelessWidget {
  const ProDetailsTile({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ListTile(
      key: const Key('pro-details-tile'),
      leading: const Icon(Icons.schedule),
      title: const Text('Çalışma saatleri ve fiyatlar'),
      subtitle:
          const Text('Profilinde görünen saatleri ve fiyat listesini düzenle.'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onOpen);
}

class ProDetailsEditScreen extends ConsumerStatefulWidget {
  const ProDetailsEditScreen({super.key});

  @override
  ConsumerState<ProDetailsEditScreen> createState() =>
      _ProDetailsEditScreenState();
}

class _ProDetailsEditScreenState extends ConsumerState<ProDetailsEditScreen> {
  ProDetails? _d;
  String? _loadError;
  String? _error;
  bool _saving = false;

  String get _handle => (ref.read(authControllerProvider).user?.handle ?? '')
      .replaceFirst('@', '');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_handle.isEmpty) {
      setState(() => _loadError = 'Önce uzman profilinizi oluşturun.');
      return;
    }
    setState(() => _loadError = null);
    try {
      final ProDetails d =
          await ref.read(proDetailsRepositoryProvider).load(_handle);
      if (mounted) setState(() => _d = d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } on Object {
      if (mounted) setState(() => _loadError = 'Bilgiler yüklenemedi.');
    }
  }

  Future<void> _save() async {
    final ProDetails d = _d!;
    final Map<String, String> errors = validateProDetails(d);
    if (errors.isNotEmpty) {
      setState(() => _error = errors.values.first);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ProDetails saved =
          await ref.read(proDetailsRepositoryProvider).save(d);
      if (!mounted) return;
      setState(() => _d = saved);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Kaydedildi.')));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) setState(() => _error = 'Kaydedilemedi, tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editRow([int? index]) async {
    final ProDetails d = _d!;
    final PriceItem? item = await showModalBottomSheet<PriceItem>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: UstanomiTokens.bgSurface,
        builder: (_) =>
            _PriceRowSheet(initial: index == null ? null : d.priceMenu[index]));
    if (item == null || !mounted) return;
    final List<PriceItem> rows = <PriceItem>[...d.priceMenu];
    if (index == null) {
      rows.add(item);
    } else {
      rows[index] = item;
    }
    setState(() => _d = d.copyWith(priceMenu: rows));
  }

  @override
  Widget build(BuildContext context) {
    final ProDetails? d = _d;
    return Scaffold(
        appBar: AppBar(
            backgroundColor: UstanomiTokens.bgPrimary,
            title: const Text('Saatler ve fiyatlar'),
            leading: backOrHome(context)),
        body: d == null
            ? Center(
                child: _loadError == null
                    ? const CircularProgressIndicator()
                    : Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(_loadError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: UstanomiTokens.textMuted))),
                        if (_handle.isNotEmpty)
                          TextButton(
                              onPressed: _load,
                              child: const Text('Tekrar dene'))
                      ]))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                children: <Widget>[
                    const Text('Çalışma durumu',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 4, children: <Widget>[
                      for (final MapEntry<String, String> m
                          in kAvailabilityLabels.entries)
                        ChoiceChip(
                            key: Key('pro-mode-${m.key}'),
                            label: Text(m.value),
                            selected: d.availabilityMode == m.key,
                            onSelected: (_) => setState(
                                () => _d = d.copyWith(availabilityMode: m.key)))
                    ]),
                    const SizedBox(height: 6),
                    Text(
                        switch (d.availabilityMode) {
                          'OPEN' =>
                            'Saatlerden bağımsız olarak açık görünürsün. Kapatmayı unutma.',
                          'CLOSED' =>
                            'Sen değiştirene kadar kapalı görünürsün (tatil, yoğunluk).',
                          'ON_DUTY_24_7' => 'Günün her saati açık görünürsün.',
                          _ => 'Aşağıdaki saatler arasında açık görünürsün.'
                        },
                        style: const TextStyle(
                            color: UstanomiTokens.textMuted, fontSize: 13)),
                    const SizedBox(height: 16),
                    Row(children: <Widget>[
                      Expanded(
                          child: _HourPicker(
                              key: const Key('pro-open-hour'),
                              label: 'Açılış',
                              value: d.openHour,
                              hours: <int>[for (int h = 0; h <= 23; h++) h],
                              onChanged: (int h) => setState(
                                  () => _d = d.copyWith(openHour: h)))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: _HourPicker(
                              key: const Key('pro-close-hour'),
                              label: 'Kapanış',
                              value: d.closeHour,
                              hours: <int>[for (int h = 1; h <= 24; h++) h],
                              onChanged: (int h) => setState(
                                  () => _d = d.copyWith(closeHour: h))))
                    ]),
                    const SizedBox(height: 24),
                    Row(children: <Widget>[
                      const Expanded(
                          child: Text('Fiyat listesi',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800))),
                      Text('${d.priceMenu.length}/$kPriceMenuMax',
                          style:
                              const TextStyle(color: UstanomiTokens.textMuted))
                    ]),
                    const SizedBox(height: 4),
                    const Text(
                        'Müşteriler bunu profilinde görür. Kesin tutarı yine teklifinde sen belirlersin.',
                        style: TextStyle(
                            color: UstanomiTokens.textMuted, fontSize: 13)),
                    for (int i = 0; i < d.priceMenu.length; i++)
                      ListTile(
                          key: Key('price-row-$i'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(d.priceMenu[i].title),
                          subtitle: Text(<String>[
                            d.priceMenu[i].priceLabel,
                            d.priceMenu[i].durationLabel
                          ].where((String s) => s.isNotEmpty).join(' · ')),
                          onTap: () => _editRow(i),
                          trailing: IconButton(
                              tooltip: 'Kalemi sil',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => setState(
                                  () => _d = d.copyWith(priceMenu: <PriceItem>[
                                        for (int j = 0;
                                            j < d.priceMenu.length;
                                            j++)
                                          if (j != i) d.priceMenu[j]
                                      ])))),
                    const SizedBox(height: 8),
                    Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                            key: const Key('price-add'),
                            onPressed: d.priceMenu.length >= kPriceMenuMax
                                ? null
                                : () => _editRow(),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Kalem ekle'))),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 16),
                      Text(_error!,
                          key: const Key('pro-details-error'),
                          style: const TextStyle(
                              color: UstanomiTokens.accentCoral))
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                        key: const Key('pro-details-save'),
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'))
                  ]));
  }
}

class _HourPicker extends StatelessWidget {
  const _HourPicker(
      {super.key,
      required this.label,
      required this.value,
      required this.hours,
      required this.onChanged});

  final String label;
  final int value;
  final List<int> hours;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
              value: hours.contains(value) ? value : hours.first,
              isDense: true,
              isExpanded: true,
              items: <DropdownMenuItem<int>>[
                for (final int h in hours)
                  DropdownMenuItem<int>(value: h, child: Text(hourLabel(h)))
              ],
              onChanged: (int? h) {
                if (h != null) onChanged(h);
              })));
}

class _PriceRowSheet extends StatefulWidget {
  const _PriceRowSheet({this.initial});
  final PriceItem? initial;

  @override
  State<_PriceRowSheet> createState() => _PriceRowSheetState();
}

class _PriceRowSheetState extends State<_PriceRowSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initial?.title ?? '');
  late final TextEditingController _price = TextEditingController(
      text: widget.initial == null ? '' : _plain(widget.initial!.priceTl));
  late final TextEditingController _duration =
      TextEditingController(text: widget.initial?.durationLabel ?? '');
  late String _type = widget.initial?.pricingType ?? 'FIXED';
  Map<String, String> _errors = const <String, String>{};

  static String _plain(double tl) => tl == tl.roundToDouble()
      ? tl.toStringAsFixed(0)
      : tl.toStringAsFixed(2).replaceFirst('.', ',');

  @override
  void dispose() {
    _title.dispose();
    _price.dispose();
    _duration.dispose();
    super.dispose();
  }

  void _submit() {
    final Map<String, String> errors = validatePriceRow(
        title: _title.text, price: _price.text, duration: _duration.text);
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }
    Navigator.of(context).pop(PriceItem(
        title: _title.text.trim(),
        priceTl: parsePriceTl(_price.text)!,
        pricingType: _type,
        durationLabel: _duration.text.trim()));
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
                widget.initial == null ? 'Fiyat kalemi ekle' : 'Kalemi düzenle',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
                key: const Key('price-title'),
                controller: _title,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    labelText: 'Hizmet',
                    hintText: 'Örn. Priz montajı',
                    errorText: _errors['title'])),
            TextField(
                key: const Key('price-amount'),
                controller: _price,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: 'Fiyat (TL)',
                    hintText: '350',
                    errorText: _errors['price'])),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: <Widget>[
              for (final MapEntry<String, String> t
                  in kPricingTypeLabels.entries)
                ChoiceChip(
                    key: Key('price-type-${t.key}'),
                    label: Text(t.value),
                    selected: _type == t.key,
                    onSelected: (_) => setState(() => _type = t.key))
            ]),
            const SizedBox(height: 4),
            TextField(
                key: const Key('price-duration'),
                controller: _duration,
                maxLength: 40,
                decoration: InputDecoration(
                    labelText: 'Süre (isteğe bağlı)',
                    hintText: 'Örn. 1 saat',
                    errorText: _errors['duration'])),
            const SizedBox(height: 8),
            FilledButton(
                key: const Key('price-submit'),
                onPressed: _submit,
                child: Text(widget.initial == null ? 'Ekle' : 'Güncelle'))
          ]));
}
