import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_controller.dart';
import '../features/legal/consent_widgets.dart';
import 'account_scope.dart';
import 'router.dart';
import 'server_gate.dart';
import 'theme.dart';

class UstanomiApp extends ConsumerStatefulWidget {
  const UstanomiApp({super.key});

  @override
  ConsumerState<UstanomiApp> createState() => _UstanomiAppState();
}

class _UstanomiAppState extends ConsumerState<UstanomiApp> {
  bool _consentSheetOpen = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(serverGateBlocksProvider)) return;
    // Bring back the saved session so nobody signs in twice.
    Future<void>.microtask(
        () => ref.read(authControllerProvider.notifier).restore());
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
        theme: buildUstanomiTheme(),
        home: const ServerNotConfiguredPage(),
      );
    }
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
        if (previous != next) resetAccountScopedState(ref.invalidate);
      },
    );
    return MaterialApp.router(
      title: 'Ustanomi',
      debugShowCheckedModeBanner: false,
      theme: buildUstanomiTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
