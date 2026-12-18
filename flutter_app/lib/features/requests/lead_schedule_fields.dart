import 'package:material_ui/material_ui.dart';

import '../../core/areas.dart';
import 'lead_models.dart';

class ScheduleInputs {
  String serviceLocation = 'CUSTOMER';
  String visitKind = 'START';
  final TextEditingController endDay = TextEditingController();
  final TextEditingController district = TextEditingController();
  final TextEditingController address = TextEditingController();
  final TextEditingController budget = TextEditingController();
  final TextEditingController day = TextEditingController();
  final TextEditingController from = TextEditingController();
  final TextEditingController until = TextEditingController();

  void dispose() {
    for (final TextEditingController field in [
      district,
      address,
      budget,
      day,
      endDay,
      from,
      until
    ]) {
      field.dispose();
    }
  }
}

class LeadScheduleFields extends StatefulWidget {
  const LeadScheduleFields(
      {super.key,
      required this.fields,
      required this.city,
      required this.errors,
      required this.direct});
  final ScheduleInputs fields;
  final String city;
  final Map<String, String> errors;
  final bool direct;

  @override
  State<LeadScheduleFields> createState() => _LeadScheduleFieldsState();
}

class _LeadScheduleFieldsState extends State<LeadScheduleFields> {
  ScheduleInputs get fields => widget.fields;
  Map<String, String> get errors => widget.errors;
  String get city => widget.city;
  bool get direct => widget.direct;

  Future<void> _day(BuildContext context, TextEditingController field) async {
    final DateTime now =
        turkeyClock(DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final DateTime? selected = await showDatePicker(
        context: context,
        firstDate: DateTime(now.year, now.month, now.day),
        lastDate: DateTime(9999, 12, 31),
        helpText: 'Uygun gün',
        cancelText: 'Vazgeç',
        confirmText: 'Seç');
    if (selected != null && context.mounted) {
      field.text = visitDay(selected);
    }
  }

  Widget _hour(BuildContext context, String label,
      TextEditingController controller, int initial) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'SS:DD',
        suffixIcon: IconButton(
          tooltip: '$label saati seç',
          icon: const Icon(Icons.schedule),
          onPressed: () async {
            final TimeOfDay? result = await showTimePicker(
              context: context,
              helpText: '$label · Türkiye saati',
              initialTime: TimeOfDay(hour: initial, minute: 0),
              cancelText: 'Vazgeç',
              confirmText: 'Seç',
              builder: (BuildContext ctx, Widget? child) => MediaQuery(
                  data:
                      MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
                  child: child!),
            );
            if (result != null && context.mounted) {
              controller.text =
                  visitHour(DateTime(2000, 1, 1, result.hour, result.minute));
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<String> districts = prioritizedDistricts(city);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (districts.isNotEmpty)
            DropdownMenu<String>(
              key: ValueKey<String>(city),
              controller: fields.district,
              label: const Text('İlçe'),
              expandedInsets: EdgeInsets.zero,
              enableFilter: true,
              requestFocusOnTap: true,
              errorText: errors['district'],
              dropdownMenuEntries: <DropdownMenuEntry<String>>[
                for (final String d in districts)
                  DropdownMenuEntry<String>(value: d, label: d),
              ],
            )
          else
            TextField(
                controller: fields.district,
                maxLength: 80,
                decoration: InputDecoration(
                    labelText: 'İlçe', errorText: errors['district'])),
          const SizedBox(height: 16),
          DropdownMenu<String>(
            key: const Key('service-location'),
            label: const Text('Hizmet yeri'),
            expandedInsets: EdgeInsets.zero,
            initialSelection: fields.serviceLocation,
            dropdownMenuEntries: const [
              DropdownMenuEntry(value: 'CUSTOMER', label: 'Müşteri adresi'),
              DropdownMenuEntry(value: 'WORKSHOP', label: 'Usta atölyesi'),
            ],
            onSelected: (value) => setState(() {
              fields.serviceLocation = value ?? 'CUSTOMER';
              if (value == 'WORKSHOP') fields.address.clear();
            }),
          ),
          const SizedBox(height: 16),
          Text('Randevu · Türkiye saati',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'SURVEY', label: Text('Keşif')),
              ButtonSegment(value: 'START', label: Text('İş başlangıcı')),
            ],
            selected: {fields.visitKind},
            onSelectionChanged: (v) =>
                setState(() => fields.visitKind = v.first),
          ),
          const SizedBox(height: 8),
          const Text(
              'Uzun işlerde yalnız keşif veya başlangıç saatlerini ayırabilirsiniz. Birkaç günü ayırmak için bitiş tarihini de seçin.'),
          const SizedBox(height: 12),
          TextField(
            key: const Key('slot-day'),
            controller: fields.day,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
                labelText: 'Gün',
                hintText: 'GG.AA.YYYY',
                suffixIcon: IconButton(
                    tooltip: 'Takvimden seç',
                    icon: const Icon(Icons.calendar_today_outlined),
                    onPressed: () => _day(context, fields.day))),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('slot-end-day'),
            controller: fields.endDay,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
                labelText: 'Bitiş günü (isteğe bağlı)',
                hintText: 'Boşsa aynı gün',
                suffixIcon: IconButton(
                    tooltip: 'Bitiş gününü seç',
                    icon: const Icon(Icons.calendar_today_outlined),
                    onPressed: () => _day(context, fields.endDay))),
          ),
          const SizedBox(height: 12),
          Row(children: <Widget>[
            Expanded(child: _hour(context, 'Başlangıç', fields.from, 10)),
            const SizedBox(width: 12),
            Expanded(child: _hour(context, 'Bitiş', fields.until, 11)),
          ]),
          if (errors['slot'] != null)
            Text(errors['slot']!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
          TextField(
              controller: fields.budget,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: 'Bütçe (isteğe bağlı)',
                  suffixText: 'TL',
                  hintText: '2500,00',
                  errorText: errors['budget'])),
          const SizedBox(height: 16),
          Text(direct
              ? 'Talep yalnız seçtiğiniz ustaya gider.'
              : 'İlçe, saat, varsa bütçe ve iş detaylarını bölgenizde uygun olan doğrulanmış ustalar görebilir.'),
          const SizedBox(height: 12),
          if (fields.serviceLocation == 'WORKSHOP')
            const Text(
                'Atölyenin açık adresi ödeme doğrulanınca İşlerim ekranında görünür.')
          else
            TextField(
                controller: fields.address,
                maxLength: 360,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                    labelText: 'Özel adres',
                    errorText: errors['address'],
                    prefixIcon: const Icon(Icons.lock_outline),
                    helperMaxLines: 4,
                    helperText:
                        'Adres, ödeme doğrulanınca yalnız sizin ve seçilen ustanın İşlerim ekranında açılır. Başlığa, açıklamaya veya fotoğrafa adres eklemeyin.')),
        ]);
  }
}
