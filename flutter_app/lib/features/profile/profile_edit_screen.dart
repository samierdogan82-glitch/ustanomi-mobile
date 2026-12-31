import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import 'service_fields.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../explore/marketplace_repository.dart' show kMarketplaceWorkModes;
import '../requests/lead_models.dart';
import 'avatar_repository.dart';

/// Edit name, city, handle and (for pros) profession title (`/profile/edit`).
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key, this.onSaved});
  final VoidCallback? onSaved;

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  late final TextEditingController _name;
  late final TextEditingController _handle;
  late final TextEditingController _title;
  late final TextEditingController _bio;
  late String _city;
  List<String> _districts = [];
  final _workshop = TextEditingController();
  bool _hasWorkshop = false;
  String _workMode = 'ONSITE';
  int _warrantyMonths = 0;
  Map<String, String> _errors = const <String, String>{};
  bool _saving = false;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _handle = TextEditingController();
    _title = TextEditingController();
    _bio = TextEditingController();
    _city = '';
    _seed(ref.read(authControllerProvider).user);
  }

  /// Fills the form from the account once it is known. On a cold start the
  /// session is still being restored when this screen opens (deep link), so
  /// [build] seeds again as soon as the user arrives.
  void _seed(AuthUser? u) {
    if (u == null || _seeded) return;
    _seeded = true;
    _name.text = u.displayName == 'Kullanıcı' ? '' : u.displayName;
    _handle.text = (u.handle ?? '').replaceFirst('@', '');
    _title.text = u.professionTitle;
    _bio.text = u.bio ?? '';
    _city = u.city;
    _districts = u.serviceDistricts.isNotEmpty
        ? u.serviceDistricts
        : [if (u.district.isNotEmpty) u.district];
    _hasWorkshop = u.hasWorkshopAddress;
    _workMode =
        ProfileUpdate.kWorkModes.contains(u.workMode) ? u.workMode : 'ONSITE';
    _warrantyMonths = u.warrantyMonths;
  }

  @override
  void dispose() {
    _name.dispose();
    _handle.dispose();
    _title.dispose();
    _bio.dispose();
    _workshop.dispose();
    super.dispose();
  }

  ProfileUpdate _draft(bool pro) => ProfileUpdate(
        fullName: _name.text,
        city: _city,
        district: pro ? (_districts.firstOrNull ?? '') : null,
        serviceDistricts: pro ? _districts : null,
        workshopAddress: !pro
            ? null
            : (_workMode == 'WORKSHOP' || _workMode == 'HYBRID')
                ? (_workshop.text.trim().isEmpty && _hasWorkshop
                    ? null
                    : _workshop.text.trim())
                : '',
        workMode: pro ? _workMode : null,
        warrantyMonths: pro ? _warrantyMonths : null,
        handle: _handle.text,
        professionTitle: pro ? _title.text : null,
        bio: _bio.text,
      );

  Future<void> _save(bool pro) async {
    final ProfileUpdate d = _draft(pro);
    final Map<String, String> errors = d.validate(isPro: pro);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(d);
      messenger
          .showSnackBar(const SnackBar(content: Text('Profil güncellendi.')));
      if (!mounted) return;
      if (widget.onSaved != null) {
        widget.onSaved!();
      } else {
        goBackOrHome(context);
      }
    } on ApiException catch (e) {
      setState(() => _errors = <String, String>{'form': e.message});
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _photoBusy = false;

  Future<void> _changePhoto() async {
    final String? path = await ref.read(avatarPickerProvider)();
    if (path == null) return;
    await _photoAction(
        () => ref.read(authControllerProvider.notifier).changeAvatar(path));
  }

  Future<void> _removePhoto() => _photoAction(
      () => ref.read(authControllerProvider.notifier).removeAvatar());

  Future<void> _photoAction(Future<void> Function() run) async {
    setState(() => _photoBusy = true);
    try {
      await run();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    final bool pro = auth.isPro;
    _seed(auth.user);
    return Scaffold(
      appBar: AppBar(
        leading: backOrHome(context),
        title: const Text('Profili düzenle'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: <Widget>[
          Center(child: UserAvatar(url: auth.user?.avatarUrl, radius: 44)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
            TextButton(
              onPressed: _photoBusy ? null : _changePhoto,
              child: const Text('Fotoğrafı değiştir'),
            ),
            if ((auth.user?.avatarUrl ?? '').isNotEmpty)
              TextButton(
                onPressed: _photoBusy ? null : _removePhoto,
                child: Text('Fotoğrafı kaldır',
                    style: TextStyle(color: context.colors.accentCoral)),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
                labelText: 'Ad soyad', errorText: _errors['fullName']),
          ),
          const SizedBox(height: 12),
          DropdownMenu<String>(
            initialSelection: _city.isEmpty ? null : _city,
            label: const Text('Şehir'),
            expandedInsets: EdgeInsets.zero,
            onSelected: (String? v) => setState(() {
              if (_city != v) {
                _city = v ?? '';
                _districts = [];
                _hasWorkshop = false;
                _workshop.clear();
              }
            }),
            dropdownMenuEntries: <DropdownMenuEntry<String>>[
              for (final String c in kLeadCities)
                DropdownMenuEntry<String>(value: c, label: c),
            ],
          ),
          if (pro && _city.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            ServiceDistrictField(
                key: ValueKey(_city),
                city: _city,
                selected: _districts,
                error: _errors['serviceDistricts'],
                onChanged: (v) => setState(() => _districts = v)),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('profile-handle'),
            controller: _handle,
            decoration: InputDecoration(
                labelText: 'Kullanıcı adı',
                prefixText: '@',
                helperText: 'Harf, rakam ve alt çizgi; profil adresiniz olur.',
                errorText: _errors['handle']),
          ),
          if (pro) ...<Widget>[
            const SizedBox(height: 12),
            ProfessionDropdown(
              controller: _title,
              errorText: _errors['professionTitle'],
              onSelected: (_) => setState(() {}),
            ),
            if (_title.text.trim().isNotEmpty &&
                (!isKnownProfession(_title.text) ||
                    !(auth.user?.professionMatched ?? true))) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                'Mevcut mesleğiniz katalogla eşleşmiyor; talep almak için listeden seçin.',
                style:
                    TextStyle(color: context.colors.accentAmber, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            Text('Çalışma şekli',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textMuted)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              key: const Key('profile-work-mode'),
              showSelectedIcon: false,
              segments: <ButtonSegment<String>>[
                for (final (String, String, IconData) m
                    in kMarketplaceWorkModes)
                  ButtonSegment<String>(
                      value: m.$1, label: Text(m.$2), icon: Icon(m.$3)),
              ],
              selected: <String>{_workMode},
              onSelectionChanged: (Set<String> s) =>
                  setState(() => _workMode = s.first),
            ),
            if (_workMode == 'WORKSHOP' || _workMode == 'HYBRID') ...[
              const SizedBox(height: 12),
              TextField(
                  controller: _workshop,
                  maxLength: 360,
                  enableSuggestions: false,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: 'Atölye adresi',
                      errorText: _errors['workshopAddress'],
                      helperMaxLines: 3,
                      helperText: _hasWorkshop
                          ? 'Adres kayıtlı. Değiştirmek için yeni adresi girin.'
                          : _workMode == 'HYBRID' &&
                                  _workshop.text.trim().length < 8
                              ? 'Uyarı: Atölye adresi eklenmediği için atölye taleplerinde görünmezsiniz.'
                              : 'Atölye talebi almak için adres ekleyin. Yalnız ödeme doğrulanınca müşteriyle paylaşılır.')),
            ],
            if (_errors['workMode'] != null)
              Text(_errors['workMode']!,
                  style: TextStyle(
                      color: context.colors.accentCoral, fontSize: 12)),
            const SizedBox(height: 12),
            DropdownMenu<int>(
              key: const Key('profile-warranty'),
              initialSelection: _warrantyMonths,
              label: const Text('İşçilik garantisi'),
              helperText:
                  'Müşteriler "garantili" filtresiyle arar; verdiğin sözü yazdır.',
              errorText: _errors['warrantyMonths'],
              expandedInsets: EdgeInsets.zero,
              onSelected: (int? v) => setState(() => _warrantyMonths = v ?? 0),
              dropdownMenuEntries: const <DropdownMenuEntry<int>>[
                DropdownMenuEntry<int>(value: 0, label: 'Garanti yok'),
                DropdownMenuEntry<int>(value: 1, label: '1 ay'),
                DropdownMenuEntry<int>(value: 3, label: '3 ay'),
                DropdownMenuEntry<int>(value: 6, label: '6 ay'),
                DropdownMenuEntry<int>(value: 12, label: '1 yıl'),
                DropdownMenuEntry<int>(value: 24, label: '2 yıl'),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _bio,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: 'Biyografi',
                hintText: 'Kendini ve işini birkaç cümleyle anlat',
                errorText: _errors['bio']),
          ),
          if (_errors['form'] != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_errors['form']!,
                style: TextStyle(color: context.colors.accentCoral)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : () => _save(pro),
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}
