import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import 'auth_controller.dart';
import 'auth_repository.dart';
import 'phone.dart';

/// Two-step SMS login: phone + what you need, then the 6-digit code.
class OtpLoginScreen extends ConsumerWidget {
  const OtpLoginScreen({super.key, this.initialServiceTitle, this.onVerified});

  final String? initialServiceTitle;
  final void Function(int leadId)? onVerified;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AuthState>(authControllerProvider,
        (AuthState? prev, AuthState next) {
      if (prev?.step != OtpStep.verified && next.step == OtpStep.verified) {
        onVerified?.call(next.leadId ?? 0);
      }
    });
    final AuthState s = ref.watch(authControllerProvider);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: UstanomiTokens.bgPrimary,
        leading: s.step == OtpStep.enterCode
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Numarayı değiştir',
                onPressed: ref.read(authControllerProvider.notifier).editPhone,
              )
            : null,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              children: <Widget>[
                Text(
                  s.step == OtpStep.enterCode
                      ? 'Kodu girin'
                      : 'Ustalardan teklif alın',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  s.step == OtpStep.enterCode
                      ? '${maskTrMobile(s.phone ?? '')} numarasına 6 haneli kod gönderdik.'
                      : 'Telefonunuzu doğrulayın, dakikalar içinde teklifler gelsin.',
                  style: const TextStyle(color: UstanomiTokens.textMuted),
                ),
                const SizedBox(height: 24),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: s.step == OtpStep.enterCode
                      ? _CodeStep(key: const ValueKey<String>('code'), state: s)
                      : _PhoneStep(
                          key: const ValueKey<String>('phone'),
                          state: s,
                          initialServiceTitle: initialServiceTitle,
                        ),
                ),
                if (s.error != null) ...<Widget>[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(s.error!,
                        style:
                            const TextStyle(color: UstanomiTokens.accentCoral)),
                  ),
                ],
                if (!ref.read(apiClientProvider).isConfigured) ...<Widget>[
                  const SizedBox(height: 24),
                  const Text('Demo modu: kod $kDemoOtp',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: UstanomiTokens.textMuted, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhoneStep extends ConsumerStatefulWidget {
  const _PhoneStep({super.key, required this.state, this.initialServiceTitle});
  final AuthState state;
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

  void _submit() => ref
      .read(authControllerProvider.notifier)
      .requestCode(rawPhone: _phone.text, serviceTitle: _title.text);

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _title,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Ne yaptırmak istiyorsunuz?',
                hintText: 'Örn. Banyo tesisatı yenileme',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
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
                prefixText: '+90 ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            _PrimaryButton(
                label: 'Kod gönder',
                busy: widget.state.busy,
                onPressed: _submit),
          ]),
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

  void _verify() =>
      ref.read(authControllerProvider.notifier).verify(_code.text);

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
              if (v.length == 6) _verify();
            },
            decoration: const InputDecoration(
                counterText: '',
                hintText: '••••••',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
              label: 'Doğrula', busy: widget.state.busy, onPressed: _verify),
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

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(
      {required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: UstanomiTokens.accentAmber,
        foregroundColor: UstanomiTokens.bgPrimary,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
      child: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                  strokeWidth: 2.5, color: UstanomiTokens.bgPrimary))
          : Text(label),
    );
  }
}
