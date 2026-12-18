import 'package:material_ui/material_ui.dart';

import '../../core/areas.dart';
import '../../core/professions.dart';

/// Searchable catalog picker for pro onboarding and profile editing.
class ProfessionDropdown extends StatelessWidget {
  const ProfessionDropdown({
    super.key,
    required this.controller,
    this.errorText,
    this.onSelected,
  });

  final TextEditingController controller;
  final String? errorText;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final List<String> options = <String>{
      ...kPilotProfessions,
      ...kAllProfessions,
    }.toList();
    final String current = controller.text.trim();
    return DropdownMenu<String>(
      controller: controller,
      initialSelection: options.contains(current) ? current : null,
      enableFilter: true,
      requestFocusOnTap: true,
      expandedInsets: EdgeInsets.zero,
      label: const Text('Meslek başlığı'),
      hintText: 'Örn. Özel Mobilya & İç Mimari',
      errorText: errorText,
      onSelected: (String? value) {
        if (value == null) return;
        controller.text = value;
        onSelected?.call(value);
      },
      dropdownMenuEntries: <DropdownMenuEntry<String>>[
        for (final String name in options)
          DropdownMenuEntry<String>(value: name, label: name),
      ],
    );
  }
}

/// A catalogue shortcut keeps custom professional titles editable.
class ProfessionMenu extends StatelessWidget {
  const ProfessionMenu(this.controller, {super.key});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Listeden meslek seç',
        icon: const Icon(Icons.expand_more),
        onSelected: (value) => controller.text = value,
        itemBuilder: (_) => [
          for (final name in {...kPilotProfessions, ...kAllProfessions})
            PopupMenuItem(value: name, child: Text(name)),
        ],
      );
}

class ServiceDistrictField extends StatefulWidget {
  const ServiceDistrictField(
      {super.key,
      required this.city,
      required this.selected,
      required this.onChanged,
      this.error});
  final String city;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final String? error;

  @override
  State<ServiceDistrictField> createState() => _ServiceDistrictFieldState();
}

class _ServiceDistrictFieldState extends State<ServiceDistrictField> {
  final entry = TextEditingController();

  @override
  void dispose() {
    entry.dispose();
    super.dispose();
  }

  void add(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty || widget.selected.contains(name)) return;
    widget.onChanged([...widget.selected, name]);
    entry.clear();
  }

  @override
  Widget build(BuildContext context) {
    final choices = prioritizedDistricts(widget.city);
    const label = 'Hizmet ilçeleri';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (choices.isEmpty)
        TextField(
            controller: entry,
            maxLength: 80,
            onSubmitted: add,
            decoration: InputDecoration(
                labelText: label,
                errorText: widget.error,
                suffixIcon: IconButton(
                    onPressed: () => add(entry.text),
                    tooltip: 'İlçe ekle',
                    icon: const Icon(Icons.add))))
      else
        DropdownMenu<String>(
          key: ValueKey(widget.selected.length),
          controller: entry,
          enableFilter: true,
          expandedInsets: EdgeInsets.zero,
          label: const Text(label),
          errorText: widget.error,
          onSelected: add,
          dropdownMenuEntries: [
            for (final d in choices)
              DropdownMenuEntry(
                  value: d, label: d, enabled: !widget.selected.contains(d)),
          ],
        ),
      const SizedBox(height: 4),
      const Text(
          'Birden fazla ilçe ekleyebilirsiniz. İlk ilçe profilinizde görünür.'),
      Wrap(spacing: 6, children: [
        for (final d in widget.selected)
          InputChip(
              label: Text(d),
              onDeleted: () => widget
                  .onChanged(widget.selected.where((v) => v != d).toList())),
      ]),
    ]);
  }
}
