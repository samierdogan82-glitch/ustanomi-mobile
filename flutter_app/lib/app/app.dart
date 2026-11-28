import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';
import 'theme.dart';

class UstanomiApp extends ConsumerWidget {
  const UstanomiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Ustanomi',
      debugShowCheckedModeBanner: false,
      theme: buildUstanomiTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
