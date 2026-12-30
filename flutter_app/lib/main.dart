import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/crash/crash_reporter.dart';
import 'core/network/retry_policy.dart';
import 'features/push/push_controller.dart';
import 'features/push/push_transport.dart';

void main() {
  // Debug builds only print (no reports from developers' machines).
  final CrashReporter crashReporter =
      CrashReporter(send: httpCrashSend(), enabled: !kDebugMode);
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installCrashHandlers(crashReporter);
    // Portrait-only product; the layouts are not designed for landscape.
    SystemChrome.setPreferredOrientations(
        <DeviceOrientation>[DeviceOrientation.portraitUp]);
    // No Firebase config in the build: the no-op transport, push stays off.
    final PushTransport push = await FirebasePushTransport.create();
    runApp(ProviderScope(
      retry: apiRetry,
      overrides: [pushTransportProvider.overrideWithValue(push)],
      child: const UstanomiApp(),
    ));
  }, (Object error, StackTrace stack) {
    if (kDebugMode) debugPrint('Uncaught: ${error.runtimeType}');
    unawaited(crashReporter.report('zone', error, stack));
  });
}
