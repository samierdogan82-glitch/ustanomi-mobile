import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../app/motion.dart';
import '../../app/brand_mark.dart';
import '../../app/nav.dart';
import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../legal/consent_widgets.dart';
import '../legal/legal_texts.dart';
import 'apple_sign_in.dart';
import 'auth_controller.dart';
import 'auth_repository.dart';
import 'phone.dart';

const String kLoginHeading = 'Ustanomi\'ye giriş yap';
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
    final TextTheme t = Theme.of(context).textTheme;
    final String heading = codeStep
        ? 'Kodu girin'
        : quote
            ? kQuoteHeading
            : (_signUp ? kSignUpHeading : kLoginHeading);
    final String subtitle = codeStep
        ? '${maskTrMobile(s.phone ?? '')} numarasına 6 haneli kod gönderdik.'
        : quote
            ? 'Telefonunuzu doğrulayın, dakikalar içinde teklifler gelsin.'
            : (_signUp
                ? 'Telefonuna bir kod göndereceğiz; hesabın birkaç saniyede hazır.'
                : 'Telefonuna gelen kodla giriş yap.');

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: codeStep
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Numarayı değiştir',
                onPressed: ref.read(authControllerProvider.notifier).editPhone,
              )
            : backOrHome(context),
      ),
      body: DecoratedBox(
        // Dark keeps the night backdrop; light gets a soft white-to-page fade.
        decoration: BoxDecoration(
            gradient: Theme.of(context).brightness == Brightness.dark
                ? UstanomiTokens.nightGradient
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                        context.colors.bgSurface,
                        context.colors.bgPrimary
                      ])),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                children: <Widget>[
                  const SizedBox(height: 8),
                  EntranceAnimation(
                    child: Center(child: _BrandBadge(codeStep: codeStep)),
                  ),
                  const SizedBox(height: 24),
                  EntranceAnimation(
                    index: 1,
                    child: Text(
                      heading,
                      textAlign: TextAlign.center,
                      style: t.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  EntranceAnimation(
                    index: 2,
                    child: Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: context.colors.textMuted, height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 28),
                  EntranceAnimation(
                    index: 3,
                    child: AnimatedSwitcher(
                      duration: Motion.of(context, Motion.base),
                      switchInCurve: Motion.enter,
                      transitionBuilder: (Widget child, Animation<double> a) =>
                          FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween<Offset>(
                                  begin: const Offset(0.08, 0),
                                  end: Offset.zero)
                              .animate(a),
                          child: child,
                        ),
                      ),
                      child: codeStep
                          ? _CodeStep(
                              key: const ValueKey<String>('code'), state: s)
                          : _PhoneStep(
                              key: const ValueKey<String>('phone'),
                              state: s,
                              quote: quote,
                              signUp: _signUp,
                              initialServiceTitle: widget.initialServiceTitle,
                            ),
                    ),
                  ),
                  if (s.error != null) ...<Widget>[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(s.error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.colors.accentCoral)),
                    ),
                  ],
                  if (s.supportNeeded) ...<Widget>[
                    const SizedBox(height: 12),
                    const _SupportLink(),
                  ],
                  if (!codeStep && !quote) ...<Widget>[
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(_signUp ? 'Hesabın var mı?' : 'Hesabın yok mu?',
                            style: TextStyle(color: context.colors.textMuted)),
                        TextButton(
                          onPressed: () => setState(() => _signUp = !_signUp),
                          child: Text(_signUp ? 'Giriş yap' : 'Hesap oluştur',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  decoration: TextDecoration.underline)),
                        ),
                      ],
                    ),
                  ],
                  if (!codeStep) ...<Widget>[
                    const SizedBox(height: 16),
                    const _ConsentLine(),
                  ],
                  if (!ref.read(apiClientProvider).isConfigured) ...<Widget>[
                    const SizedBox(height: 24),
                    Text('Demo modu: kod $kDemoOtp',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: context.colors.textMuted, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glowing brand badge that springs in once; icon changes with the step.
class _BrandBadge extends StatelessWidget {
  const _BrandBadge({required this.codeStep});
  final bool codeStep;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: Motion.reduced(context) ? 1 : 0.5, end: 1),
      duration: Motion.of(context, const Duration(milliseconds: 900)),
      curve: Curves.elasticOut,
      builder: (BuildContext context, double scale, Widget? child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: UstanomiTokens.brandGradient,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: context.colors.accentCoral.withValues(alpha: 0.45),
              blurRadius: 40,
              spreadRadius: 4,
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: Motion.of(context, Motion.base),
          transitionBuilder: (Widget child, Animation<double> a) =>
              ScaleTransition(scale: a, child: child),
          child: codeStep
              ? const Icon(Icons.sms_rounded,
                  key: ValueKey<bool>(true), size: 44, color: Colors.white)
              : const UstanomiMark(
                  key: ValueKey<bool>(false), size: 64, color: Colors.white),
        ),
      ),
    );
  }
}

class _PhoneStep extends ConsumerStatefulWidget {
  const _PhoneStep(
      {super.key,
      required this.state,
      required this.quote,
      required this.signUp,
      this.initialServiceTitle});
  final AuthState state;
  final bool quote; // ask what is needed; verify opens a lead
  final bool signUp;
  final String? initialServiceTitle;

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

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.quote) ...<Widget>[
              TextField(
                controller: _title,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Ne yaptırmak istiyorsunuz?',
                  hintText: 'Örn. Salon boyası ve alçı tamiri',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              autofillHints: const <String>[AutofillHints.telephoneNumber],
              textInputAction: TextInputAction.done,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                LengthLimitingTextInputFormatter(17),
              ],
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Cep telefonu',
                hintText: '5XX XXX XX XX',
                prefixText: 'TR +90 ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            _PrimaryButton(
                label: widget.quote
                    ? 'Kod gönder'
                    : (widget.signUp ? 'Devam' : 'Giriş yap'),
                busy: widget.state.busy,
                onPressed: _submit),
            if (ref.watch(appleSignInVisibleProvider).value ?? false)
              _AppleSignInSection(busy: widget.state.busy),
          ]),
    );
  }
}

/// "veya" + Apple button; the 18+ / terms consent is asked in a sheet first.
class _AppleSignInSection extends ConsumerWidget {
  const _AppleSignInSection({required this.busy});
  final bool busy;

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final bool? accepted = await showModalBottomSheet<bool>(
      context: context,
      builder: (_) => const _AppleConsentSheet(),
    );
    if (accepted != true) return;
    await ref
        .read(authControllerProvider.notifier)
        .signInWithApple(ageConfirmed: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 18),
        Row(children: <Widget>[
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child:
                Text('veya', style: TextStyle(color: context.colors.textMuted)),
          ),
          const Expanded(child: Divider()),
        ]),
        const SizedBox(height: 18),
        SizedBox(
          height: 52,
          child: SignInWithAppleButton(
            text: kAppleButtonLabel,
            style: SignInWithAppleButtonStyle.white,
            borderRadius: const BorderRadius.all(Radius.circular(26)),
            onPressed: busy ? () {} : () => _start(context, ref),
          ),
        ),
      ],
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
  const _CodeStep({super.key, required this.state});
  final AuthState state;

  @override
  ConsumerState<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<_CodeStep> {
  final TextEditingController _code = TextEditingController();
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
    super.dispose();
  }

  void _verify() => ref
      .read(authControllerProvider.notifier)
      .verify(_code.text, ageConfirmed: _accepted);

  @override
  Widget build(BuildContext context) {
    final DateTime? at = widget.state.resendAvailableAt;
    final int wait =
        at == null ? 0 : at.difference(DateTime.now()).inSeconds.clamp(0, 999);

    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const <String>[AutofillHints.oneTimeCode],
            textAlign: TextAlign.center,
            style: UstanomiTokens.tabularMono
                .copyWith(fontSize: 28, letterSpacing: 12),
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (String v) {
              // Auto-submit only once the consent box is ticked; otherwise
              // the user taps "Doğrula" after ticking it.
              if (v.length == 6 && _accepted) _verify();
            },
            decoration: const InputDecoration(
                counterText: '',
                hintText: '••••••',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          ConsentCheckbox(
            value: _accepted,
            onChanged: (bool v) => setState(() => _accepted = v),
          ),
          const SizedBox(height: 12),
          _PrimaryButton(
              label: 'Doğrula',
              busy: widget.state.busy,
              onPressed: _accepted ? _verify : null),
          const SizedBox(height: 8),
          TextButton(
            onPressed: wait > 0 || widget.state.busy
                ? null
                : ref.read(authControllerProvider.notifier).resend,
            child: Text(wait > 0 ? 'Yeni kod: $wait sn' : 'Kodu tekrar gönder'),
          ),
        ]);
  }
}

/// Shown once the backend locks the phone/pending code (OTP_PHONE_LOCKED /
/// OTP_LOCKED): same "copy the address" action as suspended_screen.dart,
/// no mail launcher dependency yet.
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
  final VoidCallback? onPressed; // null = disabled

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: context.colors.accentAmber,
        foregroundColor: context.colors.onAccent,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
      child: busy
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                  strokeWidth: 2.5, color: context.colors.onAccent))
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
