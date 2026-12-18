import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import '../requests/lead_models.dart';
import 'kyc_documents_repository.dart';
import 'pro_application.dart';
import '../profile/service_fields.dart';

/// Customer -> pro switch in three steps (`/become-pro`): identity (name +
/// TCKN), profession (title / city / handle), documents + consent. Opens on
/// the root navigator; on success the account is a MASTER waiting for review.
class BecomeProScreen extends ConsumerStatefulWidget {
  const BecomeProScreen({super.key, this.onSubmitted});
  final VoidCallback? onSubmitted;

  static const List<String> stepTitles = <String>[
    'Kimlik',
    'Meslek',
    'Belgeler'
  ];

  @override
  ConsumerState<BecomeProScreen> createState() => _BecomeProScreenState();
}

class _BecomeProScreenState extends ConsumerState<BecomeProScreen> {
  int _step = 0;
  ProApplication _app = const ProApplication(city: 'Konya');
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;
  late final TextEditingController _name;
  late final TextEditingController _tckn;
  late final TextEditingController _title;
  late final TextEditingController _handle;

  @override
  void initState() {
    super.initState();
    final AuthUser? u = ref.read(authControllerProvider).user;
    _app = _app.copyWith(
      fullName:
          u == null || u.displayName == 'Kullanıcı' || u.displayName == 'Siz'
              ? ''
              : u.displayName,
      city: (u?.city ?? '').isEmpty ? 'Konya' : u!.city,
      professionTitle: u?.professionTitle ?? '',
      handle: (u?.handle ?? '').replaceFirst('@', ''),
    );
    _name = TextEditingController(text: _app.fullName);
    _tckn = TextEditingController();
    _title = TextEditingController(text: _app.professionTitle);
    _handle = TextEditingController(text: _app.handle);
  }

  @override
  void dispose() {
    _name.dispose();
    _tckn.dispose();
    _title.dispose();
    _handle.dispose();
    super.dispose();
  }

  ProApplication get _draft => _app.copyWith(
        fullName: _name.text,
        tckn: _tckn.text,
        professionTitle: _title.text,
        handle: _handle.text,
      );

  void _next() {
    final ProApplication d = _draft;
    final Map<String, String> errors =
        _step == 0 ? d.validateIdentity() : d.validateProfession();
    setState(() {
      _app = d;
      _errors = errors;
      if (errors.isEmpty) _step++;
    });
  }

  void _back() => setState(() {
        _app = _draft;
        _errors = const <String, String>{};
        _step--;
      });

  Future<void> _addDocument(String category) async {
    final String? path = await ref.read(kycDocumentPickerProvider)();
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final KycDocument doc =
          await ref.read(kycDocumentsRepositoryProvider).upload(category, path);
      if (!mounted) return;
      setState(() {
        _app = _app.copyWith(documents: <KycDocument>[
          // One id card: a new scan replaces the previous one.
          ..._app.documents
              .where((KycDocument d) => !(d.isIdCard && doc.isIdCard)),
          doc,
        ]);
        _errors = const <String, String>{};
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _errors = <String, String>{'form': e.message});
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _removeDocument(KycDocument doc) => setState(() => _app = _app.copyWith(
      documents:
          _app.documents.where((KycDocument d) => d.id != doc.id).toList()));

  Future<void> _submit() async {
    final ProApplication d = _draft;
    final Map<String, String> errors = d.validate();
    setState(() {
      _app = d;
      _errors = errors;
    });
    if (errors.isNotEmpty) {
      // A problem in an earlier step sends the user back to it.
      if (d.validateIdentity().isNotEmpty) {
        setState(() => _step = 0);
      } else if (d.validateProfession().isNotEmpty) {
        setState(() => _step = 1);
      }
      return;
    }
    setState(() => _busy = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(authControllerProvider.notifier).becomePro(d);
      messenger.showSnackBar(const SnackBar(
          content: Text('Başvurun alındı; inceleme sonucunu bildireceğiz.')));
      if (!mounted) return;
      if (widget.onSubmitted != null) {
        widget.onSubmitted!();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errors = <String, String>{'form': e.message};
        if (e.errorCode == 'HANDLE_TAKEN') {
          _errors = <String, String>{'handle': e.message};
          _step = 1;
        } else if (e.errorCode == 'TCKN_TAKEN') {
          _errors = <String, String>{'tckn': e.message};
          _step = 0;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authControllerProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).canPop()
                ? context.pop()
                : context.go('/profile')),
        title: const Text('Uzman hesabına geç'),
        backgroundColor: context.colors.bgPrimary,
      ),
      body: !auth.isLoggedIn
          ? Center(
              child: FilledButton(
                  onPressed: () => context.push('/login'),
                  child: const Text('Giriş yap')))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: <Widget>[
                _StepHeader(step: _step),
                const SizedBox(height: 20),
                ...switch (_step) {
                  0 => _identityStep(),
                  1 => _professionStep(),
                  _ => _documentsStep(),
                },
                if (_errors['form'] != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(_errors['form']!,
                      style: TextStyle(color: context.colors.accentCoral)),
                ],
                const SizedBox(height: 24),
                Row(children: <Widget>[
                  if (_step > 0)
                    TextButton(
                        onPressed: _busy ? null : _back,
                        child: const Text('Geri')),
                  const Spacer(),
                  FilledButton(
                    onPressed: _busy ? null : (_step < 2 ? _next : _submit),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_step < 2 ? 'Devam' : 'Başvuruyu gönder'),
                  ),
                ]),
              ],
            ),
    );
  }

  List<Widget> _identityStep() => <Widget>[
        Text(
            'Kimlik bilgilerin yalnızca doğrulama için kullanılır; T.C. Kimlik Numaran saklanmaz, sadece özeti tutulur.',
            style: TextStyle(color: context.colors.textMuted, fontSize: 13)),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
              labelText: 'Ad soyad', errorText: _errors['fullName']),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tckn,
          keyboardType: TextInputType.number,
          maxLength: 11,
          decoration: InputDecoration(
              labelText: 'T.C. Kimlik No',
              counterText: '',
              errorText: _errors['tckn']),
        ),
      ];

  List<Widget> _professionStep() => <Widget>[
        TextField(
          controller: _title,
          decoration: InputDecoration(
              labelText: 'Meslek başlığı',
              suffixIcon: ProfessionMenu(_title),
              hintText: 'Örn. Özel Mobilya & İç Mimari',
              errorText: _errors['professionTitle']),
        ),
        const SizedBox(height: 12),
        DropdownMenu<String>(
          initialSelection: _app.city.isEmpty ? null : _app.city,
          label: const Text('Şehir'),
          errorText: _errors['city'],
          expandedInsets: EdgeInsets.zero,
          onSelected: (String? v) => setState(() => _app = _app.copyWith(
              city: v ?? '',
              serviceDistricts: v == _app.city ? _app.serviceDistricts : [])),
          dropdownMenuEntries: <DropdownMenuEntry<String>>[
            for (final String c in kLeadCities)
              DropdownMenuEntry<String>(value: c, label: c),
          ],
        ),
        const SizedBox(height: 12),
        ServiceDistrictField(
            key: ValueKey(_app.city),
            city: _app.city,
            selected: _app.serviceDistricts,
            error: _errors['serviceDistricts'],
            onChanged: (v) =>
                setState(() => _app = _app.copyWith(serviceDistricts: v))),
        const SizedBox(height: 12),
        TextField(
          controller: _handle,
          decoration: InputDecoration(
              labelText: 'Kullanıcı adı',
              prefixText: '@',
              helperText: 'Harf, rakam ve alt çizgi; profil adresin olur.',
              errorText: _errors['handle']),
        ),
      ];

  List<Widget> _documentsStep() {
    final KycDocument? idCard =
        _app.documents.where((KycDocument d) => d.isIdCard).firstOrNull;
    final List<KycDocument> certs =
        _app.documents.where((KycDocument d) => !d.isIdCard).toList();
    final bool canAddMore = _app.documents.length < kKycMaxDocuments;
    return <Widget>[
      Text(
          'Kimliğinin ön yüzünün fotoğrafı zorunlu; meslek, MEB/MYK ya da oda belgesi onayı hızlandırır.',
          style: TextStyle(color: context.colors.textMuted, fontSize: 13)),
      const SizedBox(height: 16),
      _DocumentTile(
        title: 'Kimlik fotoğrafı',
        subtitle: idCard == null ? 'Zorunlu' : 'Yüklendi',
        document: idCard,
        onAdd: _busy ? null : () => _addDocument(KycDocumentCategory.idCard),
        onRemove: idCard == null ? null : () => _removeDocument(idCard),
        addLabel: idCard == null ? 'Kimlik fotoğrafı ekle' : 'Değiştir',
      ),
      if (_errors['documentIds'] != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_errors['documentIds']!,
              style:
                  TextStyle(color: context.colors.accentCoral, fontSize: 12)),
        ),
      const SizedBox(height: 12),
      for (final KycDocument c in certs)
        _DocumentTile(
          title: 'Belge',
          subtitle: 'Yüklendi',
          document: c,
          onRemove: () => _removeDocument(c),
        ),
      if (canAddMore)
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _addDocument(KycDocumentCategory.certificate),
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
          label: const Text('Belge ekle (isteğe bağlı)'),
        ),
      const SizedBox(height: 16),
      CheckboxListTile(
        value: _app.escrowConsent,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text(
            'KVKK aydınlatma metnini okudum. Ödeme koşullarını (%88 uzman / %12 platform) kabul ediyorum.',
            style: TextStyle(fontSize: 13)),
        subtitle: _errors['escrowConsent'] != null
            ? Text(_errors['escrowConsent']!,
                style:
                    TextStyle(color: context.colors.accentCoral, fontSize: 12))
            : null,
        onChanged: (bool? v) =>
            setState(() => _app = _app.copyWith(escrowConsent: v ?? false)),
      ),
      TextButton(
        onPressed: () => context.push('/legal/kvkk'),
        child: const Text('Metinleri oku'),
      ),
    ];
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) => Row(children: <Widget>[
        for (int i = 0; i < BecomeProScreen.stepTitles.length; i++) ...<Widget>[
          if (i > 0)
            Expanded(
                child: Container(
                    height: 2,
                    color: i <= step
                        ? context.colors.accentAmber
                        : context.colors.borderSubtle)),
          Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            CircleAvatar(
              radius: 14,
              backgroundColor: i <= step
                  ? context.colors.accentAmber
                  : context.colors.bgElevated,
              child: i < step
                  ? Icon(Icons.check, size: 16, color: context.colors.onAccent)
                  : Text('${i + 1}',
                      style: TextStyle(
                          fontSize: 12,
                          color: i <= step
                              ? context.colors.onAccent
                              : context.colors.textMuted)),
            ),
            const SizedBox(height: 4),
            Text(BecomeProScreen.stepTitles[i],
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: i == step ? FontWeight.w700 : FontWeight.w400,
                    color: i == step
                        ? context.colors.textPrimary
                        : context.colors.textMuted)),
          ]),
        ],
      ]);
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.title,
    required this.subtitle,
    this.document,
    this.onAdd,
    this.onRemove,
    this.addLabel,
  });
  final String title;
  final String subtitle;
  final KycDocument? document;
  final VoidCallback? onAdd;
  final VoidCallback? onRemove;
  final String? addLabel;

  @override
  Widget build(BuildContext context) {
    final KycDocument? d = document;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: context.colors.bgElevated,
          borderRadius: BorderRadius.circular(12)),
      child: Row(children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 48,
            height: 48,
            child: d == null
                ? ColoredBox(
                    color: context.colors.bgSurface,
                    child: Icon(Icons.badge_outlined,
                        color: context.colors.textMuted))
                : Image.file(File(d.localPath),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => ColoredBox(
                        color: context.colors.bgSurface,
                        child: Icon(Icons.insert_drive_file_outlined,
                            color: context.colors.textMuted))),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(subtitle,
                    style: TextStyle(
                        color: context.colors.textMuted, fontSize: 12)),
                if (onAdd != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                        onPressed: onAdd,
                        style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 36)),
                        child: Text(addLabel ?? 'Ekle')),
                  ),
              ]),
        ),
        if (onRemove != null)
          IconButton(
              tooltip: 'Kaldır',
              icon: const Icon(Icons.close, size: 18),
              onPressed: onRemove),
      ]),
    );
  }
}
