import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_controller.dart';
import '../features/legal/consent_widgets.dart';
import '../features/messages/messages_repository.dart';
import '../features/push/push_controller.dart';
import '../features/push/push_transport.dart';
import 'account_scope.dart';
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

/// Turkish UI chrome (tooltips, copy/paste menu, date pickers, semantics).
const Locale kAppLocale = Locale('tr', 'TR');
const List<Locale> kSupportedLocales = <Locale>[kAppLocale, Locale('en', 'US')];

/// Material + Widgets + Cupertino delegates (material_ui bundles them).
const List<LocalizationsDelegate<Object?>> kLocalizationsDelegates =
    GlobalMaterialLocalizations.delegates;

/// Longest the brand splash stays while the saved session is checked; after
/// that the app opens as whatever restore() has found so far.
const Duration kRestoreSplashMax = Duration(milliseconds: 2500);

final GlobalKey<ScaffoldMessengerState> rootMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

class _UstanomiAppState extends ConsumerState<UstanomiApp> {
  bool _consentSheetOpen = false;

  /// False until the saved session was restored (or the cap passed): the
  /// router is not built before that, so a signed-in user never sees a flash
  /// of the guest feed.
  bool _booted = false;
  Timer? _splashCap;

  /// False until the first-launch check has read the device store, so the
  /// feed never flashes before the intro.
  late bool _introChecked = !ref.read(onboardingEnabledProvider);

  late final ThemeData _dark = buildUstanomiTheme();
  late final ThemeData _light =
      buildUstanomiTheme(brightness: Brightness.light);

  @override
  void initState() {
    super.initState();
    if (ref.read(serverGateBlocksProvider)) {
      _booted = true;
      return;
    }
    // Bring back the saved session so nobody signs in twice; the splash
    // waits for it, but never longer than kRestoreSplashMax.
    _splashCap = Timer(kRestoreSplashMax, _boot);
    Future<void>.microtask(
            () => ref.read(authControllerProvider.notifier).restore())
        .whenComplete(_boot);
    // The saved look; a no-op while the light theme is switched off.
    final Future<void> look = ref.read(themeModeProvider.notifier).load();
    if (!_introChecked) {
      Future.wait(<Future<void>>[
        look,
        ref.read(onboardingProvider.notifier).load(),
      ]).whenComplete(() {
        if (mounted) setState(() => _introChecked = true);
      });
    }
  }

  void _boot() {
    _splashCap?.cancel();
    _splashCap = null;
    if (mounted && !_booted) {
      setState(() => _booted = true);
      _listenToPush();
    }
  }

  final List<StreamSubscription<Object?>> _pushSubs =
      <StreamSubscription<Object?>>[];

  /// Taps on notifications open their screen; a push that arrives while the
  /// app is in front refreshes the bell and chat badges.
  void _listenToPush() {
    final PushTransport t = ref.read(pushTransportProvider);
    if (!t.available) return;
    _pushSubs
      ..add(t.openedLinks.listen(_openPushLink))
      ..add(t.foregroundMessages.listen((_) {
        ref.invalidate(notificationsProvider);
        ref.invalidate(inboxProvider);
      }));
    // The router is built on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final String? link = await t.initialLink();
      if (link != null) _openPushLink(link);
    });
  }

  void _openPushLink(String link) {
    if (!mounted || !isSafeInAppLink(link)) return;
    ref.read(routerProvider).push(link);
  }

  @override
  void dispose() {
    _splashCap?.cancel();
    for (final StreamSubscription<Object?> s in _pushSubs) {
      s.cancel();
    }
    super.dispose();
  }

  void _showSessionExpired() {
    rootMessengerKey.currentState
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: const Text(
            'Oturumun süresi doldu. Devam etmek için tekrar giriş yap.'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Giriş yap',
          onPressed: () => ref.read(routerProvider).go('/login'),
        ),
      ));
    ref.read(authControllerProvider.notifier).acknowledgeSessionExpired();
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
    // Listeners first: they must be live during the splash too, otherwise a
    // flag that flips while restoring (needsConsent, user id) is missed.
    ref.listen<bool>(
      authControllerProvider.select((AuthState s) => s.needsConsent),
      (bool? _, bool needs) {
        if (needs) _askConsent();
      },
    );
    // Another account (or none) is signed in now: drop everything the
    // previous one loaded — jobs, inbox, likes, payout details, blocks…
    ref.listen<int?>(
      authControllerProvider.select((AuthState s) => s.user?.id),
      (int? previous, int? next) {
        if (previous == next) return;
        resetAccountScopedState(ref.invalidate);
        final PushController push = ref.read(pushControllerProvider);
        unawaited(
            next == null ? push.afterSessionLost() : push.onSignedIn(next));
      },
    );
    ref.listen<bool>(
      authControllerProvider.select((AuthState s) => s.sessionExpired),
      (bool? _, bool expired) {
        if (expired) _showSessionExpired();
      },
    );
    if (ref.watch(serverGateBlocksProvider)) {
      return MaterialApp(
        title: 'Ustanomi',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: ref.watch(themeModeProvider),
        locale: kAppLocale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: const ServerNotConfiguredPage(),
      );
    }
    if (!_booted || !_introChecked) {
      return MaterialApp(
        title: 'Ustanomi',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: ref.watch(themeModeProvider),
        locale: kAppLocale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: const ColoredBox(
          key: Key('restore-splash'),
          color: UstanomiMark.tileBackground,
          child: Center(child: UstanomiMark(size: 96, tile: true)),
        ),
      );
    }
    return MaterialApp.router(
      title: 'Ustanomi',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: ref.watch(themeModeProvider),
      locale: kAppLocale,
      supportedLocales: kSupportedLocales,
      localizationsDelegates: kLocalizationsDelegates,
      scaffoldMessengerKey: rootMessengerKey,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
