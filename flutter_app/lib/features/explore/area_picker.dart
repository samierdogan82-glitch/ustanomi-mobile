import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/areas.dart';

/// Bottom sheet that picks an [Area]: all of Türkiye, a city (search box,
/// popular cities, then the seven regions) and, for the big cities, a
/// district. Returns null when dismissed without "Uygula".
Future<Area?> showAreaPicker(BuildContext context,
    {Area initial = const Area.all(), bool allowAll = true}) {
  return showModalBottomSheet<Area>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: context.colors.bgSurface,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(UstanomiTokens.radiusLg))),
    builder: (BuildContext ctx) =>
        AreaPickerSheet(initial: initial, allowAll: allowAll),
  );
}

class AreaPickerSheet extends StatefulWidget {
  const AreaPickerSheet(
      {super.key, this.initial = const Area.all(), this.allowAll = true});
  final Area initial;
  final bool allowAll;

  @override
  State<AreaPickerSheet> createState() => _AreaPickerSheetState();
}

class _AreaPickerSheetState extends State<AreaPickerSheet> {
  late String? _city = widget.initial.city;
  late String? _district = widget.initial.district;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pickCity(String? city) => setState(() {
        _city = city;
        _district = null;
        _query = '';
        _search.clear();
      });

  Area get _area => Area(
      city: (_city ?? '').isEmpty ? null : _city,
      district: (_city ?? '').isEmpty || (_district ?? '').isEmpty
          ? null
          : _district);

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final List<String> districts = prioritizedDistricts(_city);
    final List<String> matches =
        _query.isEmpty ? const <String>[] : searchCities(_query);
    return SizedBox(
      height: maxHeight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 12, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                    color: context.colors.borderSubtle,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Row(children: <Widget>[
              const Expanded(
                child: Text('Nerede hizmet istiyorsun?',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                tooltip: 'Kapat',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              key: const Key('area-search'),
              controller: _search,
              autofocus: false,
              textInputAction: TextInputAction.search,
              onChanged: (String v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Şehir ara (örn. Konya)',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Temizle',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setState(() {
                          _query = '';
                          _search.clear();
                        }),
                      ),
                filled: true,
                fillColor: context.colors.bgElevated,
                border: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(UstanomiTokens.radiusSm),
                    borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: <Widget>[
                  if (_query.isNotEmpty) ...<Widget>[
                    if (matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text('Bu adla bir şehir yok.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: context.colors.textMuted)),
                      ),
                    for (final String c in matches)
                      ListTile(
                        key: Key('area-city-$c'),
                        leading: const Icon(Icons.location_city_rounded),
                        title: Text(c),
                        subtitle: Text(regionOfCity(c)?.label ?? ''),
                        trailing: c == _city
                            ? Icon(Icons.check_rounded,
                                color: context.colors.amberText)
                            : null,
                        onTap: () => _pickCity(c),
                      ),
                  ] else ...<Widget>[
                    if (widget.allowAll)
                      _AreaTile(
                        key: const Key('area-all'),
                        icon: Icons.public_rounded,
                        title: kAllTurkeyLabel,
                        subtitle:
                            'Her yerden uzmanlar; uzaktan hizmetler dahil',
                        selected: (_city ?? '').isEmpty,
                        onTap: () => _pickCity(null),
                      ),
                    if ((_city ?? '').isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      _AreaTile(
                        icon: Icons.location_city_rounded,
                        title: _city!,
                        subtitle: districts.isEmpty
                            ? (regionOfCity(_city)?.label ?? 'Şehrin tamamı')
                            : 'İlçe seçebilirsin',
                        selected: true,
                        onTap: null,
                      ),
                      if (districts.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        const _SectionLabel('İlçe'),
                        Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                          ChoiceChip(
                            key: const Key('area-district-all'),
                            label: const Text('Tüm ilçeler'),
                            selected: (_district ?? '').isEmpty,
                            onSelected: (_) => setState(() => _district = null),
                          ),
                          for (final String d in districts)
                            ChoiceChip(
                              key: Key('area-district-$d'),
                              label: Text(d),
                              selected: _district == d,
                              onSelected: (_) => setState(() => _district = d),
                            ),
                        ]),
                      ],
                    ],
                    const SizedBox(height: 16),
                    const _SectionLabel('Popüler şehirler'),
                    Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                      for (final String c in kPopularCities)
                        ChoiceChip(
                          key: Key('area-popular-$c'),
                          label: Text(c),
                          selected: _city == c,
                          onSelected: (_) => _pickCity(c),
                        ),
                    ]),
                    const SizedBox(height: 16),
                    for (final TurkeyRegion r in kTurkeyRegions) ...<Widget>[
                      _SectionLabel(r.label),
                      Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                        for (final String c in r.cities)
                          ChoiceChip(
                            label: Text(c),
                            selected: _city == c,
                            onSelected: (_) => _pickCity(c),
                          ),
                      ]),
                      const SizedBox(height: 14),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(children: <Widget>[
              Expanded(
                child: Text(_area.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.colors.textMuted,
                        fontWeight: FontWeight.w600)),
              ),
              FilledButton(
                key: const Key('area-apply'),
                onPressed: () => Navigator.of(context).pop(_area),
                child: const Text('Uygula'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _AreaTile extends StatelessWidget {
  const _AreaTile(
      {super.key,
      required this.icon,
      required this.title,
      required this.subtitle,
      required this.selected,
      required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? context.colors.accentAmber.withValues(alpha: 0.12)
          : context.colors.bgElevated,
      borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm),
      child: ListTile(
        onTap: onTap,
        selected: selected,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UstanomiTokens.radiusSm)),
        leading: Icon(icon,
            color: selected
                ? context.colors.amberText
                : context.colors.textPrimary),
        title: Text(title,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.colors.textPrimary)),
        subtitle: Text(subtitle,
            style: TextStyle(color: context.colors.textMuted, fontSize: 12)),
        trailing: selected
            ? Icon(Icons.check_circle_rounded, color: context.colors.amberText)
            : Icon(Icons.chevron_right_rounded,
                color: context.colors.textMuted),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: context.colors.textMuted)),
    );
  }
}
