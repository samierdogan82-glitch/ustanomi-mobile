import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand_mark.dart';
import '../../app/theme.dart';
import '../../core/session/session_store.dart';
import '../auth/auth_controller.dart' show kSavedAccountKey;

/// First-launch intro: three pages, shown once per install.

const String kOnboardingPath = '/onboarding';
const String kOnboardingSeenKey = 'onboarding.seen';

/// Off in tests that start the whole app and expect the feed.
final Provider<bool> onboardingEnabledProvider =
    Provider<bool>((Ref ref) => true);

/// True while the intro still has to be shown.
class OnboardingController extends Notifier<bool> {
  @override
  bool build() => false;

  /// Startup: decide from the device store. Someone who already has a saved
  /// account used the app before this screen existed and is not shown it.
  Future<void> load() async {
    if (!ref.read(onboardingEnabledProvider)) return;
    final SessionStore store = ref.read(sessionStoreProvider);
    final bool seen = await store.read(kOnboardingSeenKey) != null ||
        await store.read(kSavedAccountKey) != null;
    state = !seen;
  }

  /// "Atla" or "Başla": never shown again on this install.
  Future<void> complete() async {
    state = false;
    await ref.read(sessionStoreProvider).write(kOnboardingSeenKey, '1');
  }
}

final NotifierProvider<OnboardingController, bool> onboardingProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);

/// Router rule: everything leads to the intro while it is pending, and the
/// intro is unreachable afterwards.
String? onboardingRedirect(bool pending, String location) {
  if (pending) return location == kOnboardingPath ? null : kOnboardingPath;
  return location == kOnboardingPath ? '/feed' : null;
}

class _Page {
  const _Page(this.icon, this.title, this.body);
  final IconData? icon; // null = the brand mark
  final String title;
  final String body;
}

const List<_Page> _pages = <_Page>[
  _Page(null, 'Ustanın işini önce izle',
      'Ustaların yaptığı işleri videoda gör, beğendiğini takip et.'),
  _Page(Icons.handshake_outlined, 'Talebini yaz, teklif al',
      'İhtiyacını anlat; ustalar sana fiyat teklifi göndersin, uygun olanı sen seç.'),
  _Page(Icons.verified_user_outlined, 'Ödemen güvende',
      'Ödemen, iş tamamlanana kadar güvenli havuzda bekler. Usta mısın? Profilinden başvur, işini göster.'),
];

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(onboardingProvider.notifier).complete();
    if (mounted) context.go('/feed');
  }

  void _next() {
    if (_index >= _pages.length - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final bool last = _index == _pages.length - 1;
    return Scaffold(
      backgroundColor: UstanomiTokens.bgPrimary,
      body: SafeArea(
        child: Column(children: <Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 8, top: 4),
              child: TextButton(
                key: const Key('onboarding-skip'),
                onPressed: _finish,
                child: const Text('Atla'),
              ),
            ),
          ),
          Expanded(
            child: PageView.builder(
              key: const Key('onboarding-pages'),
              controller: _controller,
              itemCount: _pages.length,
              onPageChanged: (int i) => setState(() => _index = i),
              itemBuilder: (BuildContext context, int i) {
                final _Page p = _pages[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        if (p.icon == null)
                          const UstanomiMark(size: 120, tile: true)
                        else
                          Icon(p.icon,
                              size: 96, color: UstanomiTokens.accentAmber),
                        const SizedBox(height: 32),
                        Text(p.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 26, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                        Text(p.body,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 16,
                                height: 1.4,
                                color: UstanomiTokens.textMuted)),
                      ]),
                );
              },
            ),
          ),
          Semantics(
            label: 'Sayfa ${_index + 1} / ${_pages.length}',
            child: ExcludeSemantics(
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    for (int i = 0; i < _pages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _index ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _index
                              ? UstanomiTokens.accentAmber
                              : UstanomiTokens.borderSubtle,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('onboarding-next'),
                onPressed: _next,
                child: Text(last ? 'Başla' : 'Devam'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
