part of 'become_pro_screen.dart';

Widget _error(String message) => Semantics(
    liveRegion: true,
    child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child:
            Text(message, style: const TextStyle(color: Color(0xffac2715)))));

Widget _tile(IconData icon, String label,
        {String? value, VoidCallback? tap, Widget? trailing}) =>
    Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
                side: const BorderSide(color: _line),
                borderRadius: BorderRadius.circular(15)),
            child: ListTile(
                minVerticalPadding: 13,
                leading: Icon(icon, color: _muted),
                onTap: tap,
                title: Text(label,
                    style: TextStyle(
                        fontSize: value == null ? 16 : 14,
                        color: value == null ? _ink : _muted)),
                subtitle: value == null
                    ? null
                    : Text(value,
                        style: const TextStyle(
                            fontSize: 16,
                            color: _ink,
                            fontWeight: FontWeight.w600)),
                trailing: trailing ??
                    (tap == null ? null : const Icon(Icons.chevron_right)))));

void _info(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
            title: const Text('Usta başvurusu'),
            content: const SingleChildScrollView(
                child: Text(
                    'Kimlik bilgilerin herkese açık profilinde gösterilmez. Başvurun onaylanana kadar teklif veremezsin. Belge eklemek için okunaklı bir fotoğraf seç.')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Tamam'))
            ]));

extension _Fields on _ApplicationState {
  Widget field(TextEditingController controller, String label, IconData icon,
          String key, {bool secure = false, Widget? suffix}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: TextField(
              controller: controller,
              obscureText: secure,
              enableSuggestions: !secure,
              autocorrect: false,
              enableInteractiveSelection: !secure,
              keyboardType: secure ? TextInputType.number : TextInputType.text,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                  labelText: label,
                  errorText: errors[key],
                  errorMaxLines: 4,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  filled: true,
                  fillColor: Colors.white,
                  prefixIcon: Icon(icon, color: _muted),
                  suffixIcon: suffix,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: const BorderSide(color: _line)))));

  Future<String?> pick(String label, List<String> items) async {
    FocusScope.of(context).unfocus();
    var filtered = items;
    return showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom),
                child: FractionallySizedBox(
                    heightFactor: 0.85,
                    child: SafeArea(
                        child: Column(children: [
                      Padding(
                          padding: const EdgeInsets.all(12),
                          child: TextField(
                              decoration: InputDecoration(
                                  labelText: label,
                                  prefixIcon: const Icon(Icons.search)),
                              onChanged: (q) => update(() => filtered = items
                                  .where((s) => s
                                      .toLowerCase()
                                      .contains(q.trim().toLowerCase()))
                                  .toList()))),
                      Expanded(
                          child: filtered.isEmpty
                              ? const Center(child: Text('Eşleşme bulunamadı.'))
                              : ListView.builder(
                                  itemCount: filtered.length,
                                  itemBuilder: (ctx, i) => ListTile(
                                      title: Text(filtered[i]),
                                      onTap: () =>
                                          Navigator.pop(ctx, filtered[i])))),
                    ]))))));
  }

  Future<void> area() async {
    final city = await pick('İl ara', {'Konya', ...kTurkeyCities}.toList());
    if (city == null || !active || !mounted) return;
    final selected =
        city == data.city ? [...data.serviceDistricts] : <String>[];
    final choices = prioritizedDistricts(city);
    final result = await showModalBottomSheet<List<String>>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom),
                child: FractionallySizedBox(
                    heightFactor: 0.8,
                    child: SafeArea(
                        child: Column(children: [
                      Expanded(
                          child: ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                            Text('$city • Hizmet ilçeleri',
                                style: Theme.of(ctx).textTheme.titleLarge),
                            const Text(
                                'İlçe seçmezsen il genelinde hizmet verirsin.'),
                            if (choices.isEmpty)
                              TextField(
                                  decoration: const InputDecoration(
                                      labelText: 'İlçe yaz ve onayla'),
                                  onSubmitted: (v) {
                                    if (v.trim().isNotEmpty &&
                                        !selected.contains(v.trim())) {
                                      update(() => selected.add(v.trim()));
                                    }
                                  }),
                            for (final d in {...choices, ...selected})
                              CheckboxListTile(
                                  value: selected.contains(d),
                                  title: Text(d),
                                  onChanged: (v) => update(() {
                                        if (v == true) {
                                          selected.add(d);
                                        } else {
                                          selected.remove(d);
                                        }
                                      })),
                          ])),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, selected),
                          child: const Text('Seçimi kaydet')),
                    ]))))));
    if (result != null && active) {
      change(data.copyWith(city: city, serviceDistricts: result));
    }
  }

  List<Widget> form() => [
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (int i = 0; i < 3; i++)
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Semantics(
                        selected: step == i,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                  height: 5,
                                  decoration: BoxDecoration(
                                      color: i <= step ? _gold : _line,
                                      borderRadius: BorderRadius.circular(4))),
                              const SizedBox(height: 8),
                              Text(
                                  const [
                                    '1  Kimlik',
                                    '2  Meslek',
                                    '3  Belgeler'
                                  ][i],
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: i <= step ? _ink : _muted)),
                            ])))),
        ]),
        const SizedBox(height: 28),
        Semantics(
            header: true,
            liveRegion: true,
            child: Text(
                const [
                  'Kimliğini doğrula',
                  'Hizmetini tanımla',
                  'Belgelerini kontrol et'
                ][step],
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w600))),
        const SizedBox(height: 16),
        if (step == 0) ...[
          field(name, 'Ad soyad', Icons.person_outline, 'fullName'),
          field(number, 'T.C. Kimlik No', Icons.lock_outline, 'tckn',
              secure: true),
          _tile(Icons.description_outlined, 'Veri kullanımı ve gizlilik',
              tap: () => context.push('/legal/kvkk')),
        ] else if (step == 1) ...[
          field(
              title, 'Meslek başlığı', Icons.build_outlined, 'professionTitle',
              suffix: IconButton(
                  tooltip: 'Meslek seç',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () async {
                    final v = await pick('Meslek ara',
                        {...kPilotProfessions, ...kAllProfessions}.toList());
                    if (active && v != null) title.text = v;
                  })),
          _tile(Icons.map_outlined, 'İl ve ilçe',
              value: [data.city, ...data.serviceDistricts].join(', '),
              tap: area),
          if (errors['serviceDistricts'] != null)
            _error(errors['serviceDistricts']!),
          if (errors['city'] != null) _error(errors['city']!),
          field(handle, 'Kullanıcı adı', Icons.alternate_email, 'handle'),
        ] else ...[
          for (final doc in data.documents)
            _tile(Icons.description_outlined,
                doc.isIdCard ? 'Kimlik belgesi' : 'Meslek belgesi',
                value: 'Yüklendi',
                trailing: IconButton(
                    tooltip: 'Belgeyi başvurudan çıkar',
                    icon: const Icon(Icons.close),
                    onPressed: () => change(data.copyWith(
                        documents: data.documents
                            .where((d) => d.id != doc.id)
                            .toList(),
                        escrowConsent: false)))),
          _tile(Icons.badge_outlined,
              data.hasIdCard ? 'Kimliği değiştir' : 'Kimlik fotoğrafı ekle',
              tap: () => add(KycDocumentCategory.idCard)),
          if (data.documents.length < kKycMaxDocuments &&
              (data.hasIdCard || data.documents.length < kKycMaxDocuments - 1))
            _tile(Icons.add, 'Ek belge yükle',
                tap: () => add(KycDocumentCategory.certificate)),
          if (errors['documentIds'] != null) _error(errors['documentIds']!),
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              checkboxShape: const CircleBorder(),
              value: data.escrowConsent,
              onChanged: (v) =>
                  change(data.copyWith(escrowConsent: v ?? false)),
              title: const Text(
                  'Bilgilerin doğruluğunu, KVKK metnini ve ödeme koşullarını onaylıyorum.')),
          if (errors['escrowConsent'] != null) _error(errors['escrowConsent']!),
          _tile(Icons.description_outlined, 'Kullanım koşulları',
              tap: () => context.push('/legal/kullanim-kosullari')),
          _tile(Icons.privacy_tip_outlined, 'KVKK metni',
              tap: () => context.push('/legal/kvkk')),
        ],
      ];
}
