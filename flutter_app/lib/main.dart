import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/crash/crash_reporter.dart';
import 'core/network/retry_policy.dart';

void main() {
  // Debug builds only print (no reports from developers' machines).
  final CrashReporter crashReporter =
      CrashReporter(send: httpCrashSend(), enabled: !kDebugMode);
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    installCrashHandlers(crashReporter);
    // Portrait-only product; the layouts are not designed for landscape.
    SystemChrome.setPreferredOrientations(
        <DeviceOrientation>[DeviceOrientation.portraitUp]);
    runApp(const ProviderScope(retry: apiRetry, child: UstanomiApp()));
  }, (Object error, StackTrace stack) {
    debugPrint('Uncaught: $error');
    unawaited(crashReporter.report('zone', error, stack));
  });
}
