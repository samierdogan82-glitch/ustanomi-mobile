import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/create_sheet.dart';
import '../../app/floating_nav.dart';
import '../../app/motion.dart';
import '../../app/nav.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../legal/consent_widgets.dart';
import '../legal/legal_texts.dart';
import '../messages/inbox_screen.dart' show kInboxPath;
import 'apple_sign_in.dart';
import 'auth_controller.dart';
import 'auth_repository.dart';
import 'phone.dart';

/// UST-150 Ekran 002 ("Giriş yap") ve Ekran 003 ("Telefonunu doğrula").
const String kLoginHeading = 'Giriş yap';
const String kSignUpHeading = 'Hesap oluştur';
const String kQuoteHeading = 'Uzmanlardan teklif alın';

/// Two-step SMS sign-in: phone, then the 6-digit code. Opened with a job title
/// (the "Teklif al" flow) it also asks what is needed and verify opens a lead;
/// opened without one it is a plain sign-in / sign-up.
class OtpLoginScreen extends ConsumerStatefulWidget {
  const OtpLoginScreen({super.key, this.initialServiceTitle, this.onVerified});

  final String? initialServiceTitle;
  final void Function(int leadId)? onVerified;

  @override
  ConsumerState<OtpLoginScreen> createState() => _OtpLoginScreenState();
}

class _OtpLoginScreenState extends ConsumerState<OtpLoginScreen> {
  /// Sign-up wording; the flow is the same (a verified phone creates the account).
  bool _signUp = false;

  void _showInfo(BuildContext context, bool codeStep) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                codeStep ? 'Tek kullanımlık doğrulama' : 'Telefonla giriş',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                codeStep
                    ? 'Kod tek kullanımlıktır. Süresi dolduğunda yenisini isteyebilirsin.'
                    : 'Giriş tamamlanınca kayıtlı taslağına veya seçtiğin iş akışına dönülür.',
                style: Theme.of(sheet)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: sheet.colors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (prev?.step != OtpStep.verified && next.step == OtpStep.verified) {
        widget.onVerified?.call(next.leadId ?? 0);
      }
    });
    final AuthState s = ref.watch(authControllerProvider);

    final bool codeStep = s.step == OtpStep.enterCode;
    final bool quote = (widget.initialServiceTitle ?? '').isNotEmpty ||
        s.serviceTitle.isNotEmpty;
    final UstanomiColors c = context.colors;
    final String heading = codeStep
        ? 'Telefonunu doğrula'
        : quote
            ? kQuoteHeading
            : (_signUp ? kSignUpHeading : kLoginHeading);
    final String subtitle = codeStep
        ? '${maskTrMobile(s.phone ?? '')} numarasına gelen kodu gir.'
        : quote
            ? 'Telefonunuzu doğrulayın, dakikalar içinde teklifler gelsin.'
            : (_signUp
                ? 'Telefonuna tek kullanımlık kod göndereceğiz.'
                : 'Tek kullanımlık kod göndereceğiz.');

    return Scaffold(
      backgroundColor: c.bgPrimary,
      appBar: AppBar(
        backgroundColor: c.bgPrimary,
        leading: codeStep
            ? IconButton(
                icon: const Icon(Icons.chevron_left_rounded, size: 28),
                tooltip: 'Numarayı değiştir',
                onPressed: ref.read(authControllerProvider.notifier).editPhone,
              )
            : backOrHome(context),
        title: Text(heading),
        actions: <Widget>[
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => _showInfo(context, codeStep),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double minHeight =
                    (constraints.maxHeight - 24).clamp(0.0, double.infinity);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: AnimatedSwitcher(
                    duration: Motion.of(context, Motion.base),
                    switchInCurve: Motion.enter,
                    layoutBuilder: (Widget? currentChild,
                            List<Widget> previousChildren) =>
                        Stack(
                      alignment: Alignment.topCenter,
                      children: <Widget>[
                        ...previousChildren,
                        if (currentChild != null) currentChild,
                      ],
                    ),
                    transitionBuilder: (Widget child, Animation<double> a) =>
                        FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween<Offset>(
                                begin: const Offset(0.06, 0),
                                end: Offset.zero)
                            .animate(a),
                        child: child,
                      ),
                    ),
                    child: codeStep
                        ? _CodeStep(
                            key: const ValueKey<String>('code'),
                            state: s,
                            subtitle: subtitle,
                            minHeight: minHeight,
                            extraFooter: <Widget>[
                              if (s.error != null) ...<Widget>[
                                const SizedBox(height: 12),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(s.error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: c.accentCoral)),
                                ),
                              ],
                              if (s.supportNeeded) ...<Widget>[
                                const SizedBox(height: 8),
                                const _SupportLink(),
                              ],
                            ],
                          )
                        : _PhoneStep(
                            key: const ValueKey<String>('phone'),
                            state: s,
                            subtitle: subtitle,
                            minHeight: minHeight,
                            quote: quote,
                            signUp: _signUp,
                            initialServiceTitle: widget.initialServiceTitle,
                            extraFooter: <Widget>[
                              if (s.error != null) ...<Widget>[
                                const SizedBox(height: 12),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(s.error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: c.accentCoral)),
                                ),
                              ],
                              if (s.supportNeeded) ...<Widget>[
                                const SizedBox(height: 8),
                                const _SupportLink(),
                              ],
                              if (!quote) ...<Widget>[
                                const SizedBox(height: 12),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Text(
                                        _signUp
                                            ? 'Hesabın var mı?'
                                            : 'Hesabın yok mu?',
                                        style: TextStyle(color: c.textMuted)),
                                    TextButton(
                                      onPressed: () =>
                                          setState(() => _signUp = !_signUp),
                                      child: Text(
                                          _signUp ? 'Giriş yap' : 'Hesap oluştur',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              decoration:
                                                  TextDecoration.underline)),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 6),
                              const _ConsentLine(),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        items: UstanomiShell.tabs,
        selectedIndex: 3,
        onSelect: (int idx) {
          switch (idx) {
            case 0:
              context.go('/feed');
            case 1:
              context.go('/explore');
            case 2:
              context.go(kInboxPath);
            case 3:
              context.go('/profile');
          }
        },
        onAction: () => showCreateSheet(context),
        actionTooltip: 'Oluştur',
      ),
    );
  }
}

class _PhoneStep extends ConsumerStatefulWidget {
  const _PhoneStep({
    super.key,
    required this.state,
    required this.subtitle,
    required this.minHeight,
    required this.quote,
    required this.signUp,
    this.initialServiceTitle,
    this.extraFooter = const <Widget>[],
  });
  final AuthState state;
  final String subtitle;
  final double minHeight;
  final bool quote;
  final bool signUp;
  final String? initialServiceTitle;
  final List<Widget> extraFooter;

  @override
  ConsumerState<_PhoneStep> createState() => _PhoneStepState();
}

class _PhoneStepState extends ConsumerState<_PhoneStep> {
  late final TextEditingController _title = TextEditingController(
      text: widget.state.serviceTitle.isNotEmpty
          ? widget.state.serviceTitle
          : widget.initialServiceTitle);
  final TextEditingController _phone = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() => ref.read(authControllerProvider.notifier).requestCode(
      rawPhone: _phone.text, serviceTitle: widget.quote ? _title.text : '');

  Future<void> _startApple(BuildContext context) async {
    final bool? accepted = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (_) => const _AppleConsentSheet(),
    );
    if (accepted != true) return;
    await ref
        .read(authControllerProvider.notifier)
        .signInWithApple(ageConfirmed: true);
  }

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final bool appleVisible =
        ref.watch(appleSignInVisibleProvider).value ?? false;

    return AutofillGroup(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.minHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  widget.subtitle,
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: c.textPrimary),
                ),
                const SizedBox(height: 18),
                if (widget.quote) ...<Widget>[
            _CardBox(
              child: TextField(
                controller: _title,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Ne yaptırmak istiyorsunuz?',
                  hintText: 'Örn. Salon boyası ve alçı tamiri',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _CardBox(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: <Widget>[
                  Icon(Icons.smartphone_outlined, color: c.textMuted, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Cep telefonu',
                            style: TextStyle(color: c.textMuted, fontSize: 12)),
                        Row(
                          children: <Widget>[
                            Text(
                              'TR +90 ',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                autofillHints: const <String>[
                                  AutofillHints.telephoneNumber
                                ],
                                textInputAction: TextInputAction.done,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                                inputFormatters: <TextInputFormatter>[
                                  FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9+ ]')),
                                  LengthLimitingTextInputFormatter(17),
                                ],
                                onSubmitted: (_) => _submit(),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding:
                                      EdgeInsets.symmetric(vertical: 6),
                                  hintText: '5XX XXX XX XX',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _CardBox(
            child: _SettingsCardRow(
              icon: Icons.description_outlined,
              label: 'Aydınlatma metni',
              title: 'Verilerini nasıl kullanıyoruz?',
              onTap: () => context.push('/legal/kvkk'),
            ),
          ),
          if (appleVisible) ...<Widget>[
            const SizedBox(height: 12),
            _CardBox(
              child: _SettingsCardRow(
                icon: Icons.person_outline,
                title: kAppleButtonLabel,
                onTap: widget.state.busy ? () {} : () => _startApple(context),
              ),
            ),
          ],
                if (!ref.read(apiClientProvider).isConfigured) ...<Widget>[
                  const SizedBox(height: 12),
                  Text('Demo modu: kod $kDemoOtp',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.textMuted, fontSize: 12)),
                ],
                ...widget.extraFooter,
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _PrimaryButton(
                label: widget.quote ? 'Kod gönder' : 'Kodu gönder',
                busy: widget.state.busy,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppleConsentSheet extends StatefulWidget {
  const _AppleConsentSheet();

  @override
  State<_AppleConsentSheet> createState() => _AppleConsentSheetState();
}

class _AppleConsentSheetState extends State<_AppleConsentSheet> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ConsentCheckbox(
              value: _accepted,
              onChanged: (bool v) => setState(() => _accepted = v),
            ),
            const SizedBox(height: 16),
            _PrimaryButton(
              label: 'Devam',
              busy: false,
              onPressed:
                  _accepted ? () => Navigator.of(context).pop(true) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeStep extends ConsumerStatefulWidget {
  const _CodeStep({
    super.key,
    required this.state,
    required this.subtitle,
    required this.minHeight,
    this.extraFooter = const <Widget>[],
  });
  final AuthState state;
  final String subtitle;
  final double minHeight;
  final List<Widget> extraFooter;

  @override
  ConsumerState<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<_CodeStep> {
  final TextEditingController _code = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _ticker;

  /// 18+ and legal texts checkbox; "Doğrula" stays disabled until it is set.
  bool _accepted = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _verify() => ref
      .read(authControllerProvider.notifier)
      .verify(_code.text, ageConfirmed: _accepted);

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final DateTime? at = widget.state.resendAvailableAt;
    final int wait =
        at == null ? 0 : at.difference(DateTime.now()).inSeconds.clamp(0, 999);
    final String digits = _code.text;

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.minHeight),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.subtitle,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(color: c.textPrimary),
              ),
              const SizedBox(height: 18),
              // Six individual digit boxes (UST-150 Ekran 003) backed by one
        // synchronized TextField so keyboard autofill and widget tests both work.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _focus.requestFocus(),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  for (int i = 0; i < 6; i++)
                    Expanded(
                      child: Container(
                        height: 58,
                        margin: EdgeInsets.only(right: i == 5 ? 0 : 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: i == digits.length && _focus.hasFocus
                                ? c.cta
                                : c.borderSubtle,
                            width:
                                i == digits.length && _focus.hasFocus ? 2 : 1,
                          ),
                        ),
                        child: Text(
                          i < digits.length ? digits[i] : '',
                          style: UstanomiTokens.tabularMono.copyWith(
                            fontSize: 22,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Opacity(
                opacity: 0.01,
                child: TextField(
                  controller: _code,
                  focusNode: _focus,
                  autofocus: true,
                  showCursor: false,
                  cursorColor: Colors.transparent,
                  enableInteractiveSelection: false,
                  style: const TextStyle(color: Colors.transparent),
                  keyboardType: TextInputType.number,
                  autofillHints: const <String>[AutofillHints.oneTimeCode],
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (String v) {
                    setState(() {});
                    if (v.length == 6 && _accepted) _verify();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _CardBox(
          child: Column(
            children: <Widget>[
              _SettingsCardRow(
                icon: Icons.access_time,
                title: 'Kodu tekrar gönder',
                subtitle: wait > 0
                    ? '00.${wait.toString().padLeft(2, '0')} sonra'
                    : 'Şimdi yeni kod iste',
                showChevron: wait == 0,
                onTap: wait > 0 || widget.state.busy
                    ? null
                    : ref.read(authControllerProvider.notifier).resend,
              ),
              Divider(height: 1, color: c.borderSubtle),
              _SettingsCardRow(
                icon: Icons.edit_outlined,
                title: 'Numarayı değiştir',
                onTap: widget.state.busy
                    ? null
                    : ref.read(authControllerProvider.notifier).editPhone,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ConsentCheckbox(
          value: _accepted,
          onChanged: (bool v) => setState(() => _accepted = v),
        ),
              if (!ref.read(apiClientProvider).isConfigured) ...<Widget>[
                const SizedBox(height: 8),
                Text('Demo modu: kod $kDemoOtp',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textMuted, fontSize: 12)),
              ],
              ...widget.extraFooter,
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _PrimaryButton(
              label: 'Doğrula',
              busy: widget.state.busy,
              onPressed: _accepted ? _verify : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardBox extends StatelessWidget {
  const _CardBox({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return Material(
      color: c.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _SettingsCardRow extends StatelessWidget {
  const _SettingsCardRow({
    required this.icon,
    required this.title,
    this.label,
    this.subtitle,
    this.showChevron = true,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? label;
  final String? subtitle;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 62),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 22, color: c.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (label != null) ...<Widget>[
                      Text(label!,
                          style: TextStyle(color: c.textMuted, fontSize: 12)),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      title,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: c.textPrimary),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(subtitle!,
                          style: TextStyle(color: c.textMuted, fontSize: 13)),
                    ],
                  ],
                ),
              ),
              if (showChevron)
                Icon(Icons.chevron_right_rounded, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown once the backend locks the phone/pending code (OTP_PHONE_LOCKED /
/// OTP_LOCKED): same "copy the address" action as suspended_screen.dart.
class _SupportLink extends StatelessWidget {
  const _SupportLink();

  Future<void> _copySupportAddress(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: kSupportEmail));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Destek e-posta adresi kopyalandı: $kSupportEmail')));
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => _copySupportAddress(context),
      icon: const Icon(Icons.mail_outline, size: 18),
      label: Text('Destek: $kSupportEmail'),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(
      {required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: c.cta,
        foregroundColor: c.onCta,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
      child: busy
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onCta))
          : Text(label),
    );
  }
}

/// "Devam ederek kabul edersiniz" line with links to the legal documents.
class _ConsentLine extends StatelessWidget {
  const _ConsentLine();

  @override
  Widget build(BuildContext context) {
    final TextStyle base =
        TextStyle(color: context.colors.textMuted, fontSize: 12, height: 1.4);
    final TextStyle link = TextStyle(
        color: context.colors.amberText,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        decoration: TextDecoration.underline,
        decorationColor: context.colors.amberText);
    Widget doc(String slug, String label) => GestureDetector(
          onTap: () => context.push('/legal/$slug'),
          child: Text(label, style: link),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: <Widget>[
        Text('Devam ederek', style: base),
        doc('kullanim-kosullari', 'Kullanım Koşulları'),
        Text('kabul etmiş,', style: base),
        doc('kvkk', 'KVKK Aydınlatma Metni'),
        Text('okumuş sayılırsınız.', style: base),
      ],
    );
  }
}
