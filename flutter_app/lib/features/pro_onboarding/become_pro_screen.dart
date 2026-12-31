import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/areas.dart';
import '../../core/network/api_client.dart';
import '../../core/professions.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_repository.dart';
import 'kyc_documents_repository.dart';
import 'pro_application.dart';

part 'pro_application_fields.dart';
part 'pro_review.dart';

const _ink = Color(0xff211c17);
const _muted = Color(0xff70675f);
const _line = Color(0xffe7dbcd);
const _green = Color(0xff18694d);
const _gold = Color(0xfffda822);

class BecomeProScreen extends ConsumerWidget {
  const BecomeProScreen({super.key, this.onSubmitted});
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth.user;
    if (auth.restoring) {
      return const Scaffold(
          body: Center(
              child: CircularProgressIndicator(
                  semanticsLabel: 'Oturum yükleniyor')));
    }
    if (!auth.isLoggedIn ||
        auth.isSuspended ||
        auth.needsConsent ||
        user == null ||
        !{'MASTER', 'CUSTOMER'}.contains(user.role) ||
        user.id <= 0) {
      return Scaffold(
          appBar: AppBar(title: const Text('Usta ol')),
          body: const Center(
              child: Text('Başvuru için uygun bir oturum gerekli.')));
    }
    return Theme(
        data: ThemeData(
          scaffoldBackgroundColor: const Color(0xfffdfaf6),
          colorScheme: ColorScheme.fromSeed(seedColor: _green).copyWith(
              primary: _green,
              onSurface: _ink,
              surface: const Color(0xfffdfaf6)),
          dividerColor: _line,
          visualDensity: VisualDensity.standard,
        ),
        child: _Application(
            key: ValueKey(user.id), user: user, onDone: onSubmitted));
  }
}

class _Application extends ConsumerStatefulWidget {
  const _Application({super.key, required this.user, this.onDone});
  final AuthUser user;
  final VoidCallback? onDone;
  @override
  ConsumerState<_Application> createState() => _ApplicationState();
}

class _ApplicationState extends ConsumerState<_Application> {
  int step = 0;
  bool busy = false, correcting = false;
  double? progress;
  final name = TextEditingController(),
      number = TextEditingController(),
      handle = TextEditingController(),
      title = TextEditingController();
  late ProApplication data;
  Map<String, String> errors = const {};
  bool get demo => ref.read(authRepositoryProvider) is DemoAuthRepository;
  bool get reviewing =>
      !widget.user.canApplyForPro || (widget.user.kycRejected && !correcting);
  bool get active =>
      mounted && ref.read(authControllerProvider).user?.id == widget.user.id;
  ProApplication get draft => data.copyWith(
      fullName: name.text,
      tckn: number.text,
      handle: handle.text,
      professionTitle: title.text);

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    name.text =
        {'Siz', 'Kullanıcı'}.contains(u.displayName) ? '' : u.displayName;
    handle.text = (u.handle ?? '').replaceFirst('@', '');
    title.text = u.professionTitle;
    data = ProApplication(
        city: kTurkeyCities.contains(u.city) ? u.city : 'Konya',
        serviceDistricts:
            kTurkeyCities.contains(u.city) ? u.serviceDistricts : const []);
  }

  @override
  void dispose() {
    for (final c in [name, number, title, handle]) {
      c.dispose();
    }
    super.dispose();
  }

  void clearPrivate() {
    number.clear();
    data = data.copyWith(documents: const [], escrowConsent: false, tckn: '');
  }

  void back() {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (!reviewing && (step > 0 || correcting)) {
      setState(() {
        if (step > 0) {
          step--;
        } else {
          correcting = false;
          clearPrivate();
        }
        errors = const {};
        data = data.copyWith(escrowConsent: false);
      });
    } else if (reviewing && widget.onDone != null) {
      widget.onDone!();
    } else if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      GoRouter.maybeOf(context)?.go('/profile');
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !active) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      errors = const {};
    });
    try {
      await action();
    } catch (e) {
      if (!active) return;
      final ex = e is ApiException ? e : null;
      setState(() {
        if (ex?.errorCode == 'HANDLE_TAKEN') {
          step = 1;
          errors = {'handle': 'Bu kullanıcı adı alınmış.'};
        } else if (ex?.errorCode == 'TCKN_TAKEN') {
          step = 0;
          number.clear();
          errors = {'tckn': 'Kimlik bilgilerini kontrol et.'};
        } else {
          errors = {
            'form': switch (ex?.statusCode) {
              401 || 403 => 'Oturumunu ve başvuru yetkini kontrol et.',
              409 => 'Başvuru durumun değişmiş olabilir. Profilini yenile.',
              429 => 'Deneme sınırına ulaştın. Daha sonra tekrar dene.',
              400 || 422 => 'Bilgileri ve belgeleri kontrol et.',
              _ => 'İşlem doğrulanamadı. Bağlantını kontrol edip tekrar dene.',
            }
          };
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  Future<void> add(String category) => run(() async {
        final path = await ref.read(kycDocumentPickerProvider)();
        if (!active || path == null || !widget.user.canApplyForPro) return;
        final repo = ref.read(kycDocumentsRepositoryProvider);
        if ((demo && repo is ApiKycDocumentsRepository) ||
            (!demo && repo is DemoKycDocumentsRepository)) {
          throw ApiException('Dosya sağlayıcısı uyuşmuyor.');
        }
        final doc = await repo.upload(category, path, onProgress: (p) {
          if (active && busy && p.isFinite) {
            setState(() => progress = p.clamp(0.0, 1.0).toDouble());
          }
        });
        if (!active) return;
        if (doc.id <= 0 || doc.category != category) {
          throw ApiException('Geçersiz belge.');
        }
        setState(() => data = data.copyWith(escrowConsent: false, documents: [
              ...data.documents.where((d) => !(doc.isIdCard && d.isIdCard)),
              doc
            ]));
      });

  void change(ProApplication value) => setState(() {
        data = value;
        errors = const {};
      });
  void fix() => setState(() {
        clearPrivate();
        correcting = true;
        step = 0;
        errors = const {};
      });
  void next() {
    if (busy || reviewing) return;
    FocusScope.of(context).unfocus();
    final submit = step == 2;
    final value = draft;
    final validation = step == 0
        ? value.validateIdentity()
        : step == 1
            ? value.validateProfession()
            : value.validate();
    setState(() {
      errors = validation;
      if (validation.isNotEmpty) {
        if (value.validateIdentity().isNotEmpty) {
          step = 0;
        } else if (value.validateProfession().isNotEmpty) {
          step = 1;
        }
      } else if (step < 2) {
        step++;
        return;
      }
    });
    if (!submit || validation.isNotEmpty || !value.escrowConsent) return;
    run(() async {
      await ref.read(authControllerProvider.notifier).becomePro(value);
      if (active) {
        setState(() {
          clearPrivate();
          correcting = false;
          step = 0;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final status = reviewing;
    final heading = status ? _reviewTitle(u) : 'Usta ol';
    return PopScope(
        canPop: !busy && (status || (step == 0 && !correcting)),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) back();
        },
        child: Scaffold(
            appBar: AppBar(
                leading: IconButton(
                    tooltip: 'Geri',
                    onPressed: busy ? null : back,
                    icon: const Icon(Icons.arrow_back_ios_new, size: 20)),
                title: Text(heading,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                actions: [
                  IconButton(
                      tooltip: 'Başvuru bilgisi',
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => _info(context))
                ]),
            body: SafeArea(
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                                key: ValueKey((status, step, u.kycStatus)),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                        minHeight: box.maxHeight),
                                    child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            20, 12, 20, 18),
                                        child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              AbsorbPointer(
                                                  absorbing: busy,
                                                  child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        if (demo)
                                                          const Text(
                                                              'Örnek mod • Gerçek belge kullanma. Başvuru gönderilmez.',
                                                              style: TextStyle(
                                                                  color:
                                                                      _muted)),
                                                        if (status)
                                                          ...review(u)
                                                        else
                                                          ...form(),
                                                        if (errors['form'] !=
                                                            null)
                                                          _error(
                                                              errors['form']!),
                                                      ])),
                                              Padding(
                                                  padding: const EdgeInsets.only(
                                                      top: 24),
                                                  child: FilledButton(
                                                      key: const Key(
                                                          'pro-primary'),
                                                      onPressed: busy
                                                          ? null
                                                          : status
                                                              ? reviewAction(u)
                                                              : next,
                                                      style: FilledButton.styleFrom(
                                                          backgroundColor:
                                                              _gold,
                                                          foregroundColor: _ink,
                                                          minimumSize:
                                                              const Size.fromHeight(
                                                                  52)),
                                                      child: busy
                                                          ? SizedBox.square(
                                                              dimension: 22,
                                                              child: CircularProgressIndicator(
                                                                  value:
                                                                      progress,
                                                                  semanticsLabel:
                                                                      'İşlem sürüyor',
                                                                  strokeWidth:
                                                                      2))
                                                          : Text(
                                                              status
                                                                  ? reviewLabel(
                                                                      u)
                                                                  : const [
                                                                      'Mesleğe geç',
                                                                      'Belgelere geç',
                                                                      'İncelemeye gönder'
                                                                    ][step],
                                                              textAlign: TextAlign
                                                                  .center,
                                                              style: const TextStyle(
                                                                  fontWeight: FontWeight.bold,
                                                                  fontSize: 16)))),
                                            ]))))))))));
  }
}
