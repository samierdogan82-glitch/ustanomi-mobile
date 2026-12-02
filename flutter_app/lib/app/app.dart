import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_controller.dart';
import '../features/legal/consent_widgets.dart';
import '../features/onboarding/onboarding.dart';
import 'brand_mark.dart';
import 'router.dart';
import 'server_gate.dart';
import 'theme.dart';
import 'theme_mode.dart';

class UstanomiApp extends ConsumerStatefulWidget {
  const UstanomiApp({super.key});

  @override
  ConsumerState<UstanomiApp> createState() => _UstanomiAppState();
}

class _UstanomiAppState extends ConsumerState<UstanomiApp> {
  bool _consentSheetOpen = false;

  /// False until the first-launch check has read the device store, so the
  /// feed never flashes before the intro.
  late bool _ready = !ref.read(onboardingEnabledProvider);

  late final ThemeData _dark = buildUstanomiTheme();
  late final ThemeData _light =
      buildUstanomiTheme(brightness: Brightness.light);

  @override
  void initState() {
    super.initState();
    if (ref.read(serverGateBlocksProvider)) return;
    // Bring back the saved session so nobody signs in twice.
    Future<void>.microtask(
        () => ref.read(authControllerProvider.notifier).restore());
    // The saved look; a no-op while the light theme is switched off.
    final Future<void> look = ref.read(themeModeProvider.notifier).load();
    if (!_ready) {
      Future.wait(<Future<void>>[
        look,
        ref.read(onboardingProvider.notifier).load(),
      ]).whenComplete(() {
        if (mounted) setState(() => _ready = true);
      });
    }
  }

  /// The legal texts changed since this account accepted them: ask again on
  /// the root navigator so the sheet covers the floating menu too. Waits for
  /// the first frame when restore() finishes before the router has built.
  void _askConsent() {
    if (_consentSheetOpen) return;
    final BuildContext? root =
        ref.read(routerProvider).configuration.navigatorKey.currentContext;
    if (root == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(authControllerProvider).needsConsent) {
          _askConsent();
        }
      });
      return;
    }
    _consentSheetOpen = true;
    showReconsentSheet(root).whenComplete(() => _consentSheetOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(serverGateBlocksProvider)) {
      return MaterialApp(
        title: 'Ustanomi',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: ref.watch(themeModeProvider),
        home: const ServerNotConfiguredPage(),
      );
    }
    // Registered before the splash branch: restore() can finish first.
    ref.listen<bool>(
      authControllerProvider.select((AuthState s) => s.needsConsent),
      (bool? _, bool needs) {
        if (needs) _askConsent();
      },
    );
    if (!_ready) {
      return MaterialApp(
        title: 'Ustanomi',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: ref.watch(themeModeProvider),
        home: const Scaffold(
          backgroundColor: UstanomiTokens.bgPrimary,
          body: Center(child: UstanomiMark(size: 96, tile: true)),
        ),
      );
    }
    return MaterialApp.router(
      title: 'Ustanomi',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
