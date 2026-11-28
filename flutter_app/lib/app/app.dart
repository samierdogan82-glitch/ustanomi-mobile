import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_controller.dart';
import 'router.dart';
import 'theme.dart';

class UstanomiApp extends ConsumerStatefulWidget {
  const UstanomiApp({super.key});

  @override
  ConsumerState<UstanomiApp> createState() => _UstanomiAppState();
}

class _UstanomiAppState extends ConsumerState<UstanomiApp> {
  @override
  void initState() {
    super.initState();
    // Bring back the saved session so nobody signs in twice.
    Future<void>.microtask(
        () => ref.read(authControllerProvider.notifier).restore());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Ustanomi',
      debugShowCheckedModeBanner: false,
      theme: buildUstanomiTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
