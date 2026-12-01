import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/crash/crash_reporter.dart';

void main() {
  // Debug builds only print (no reports from developers' machines).
  final CrashReporter crashReporter =
      CrashReporter(send: httpCrashSend(), enabled: !kDebugMode);
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    installCrashHandlers(crashReporter);
    runApp(const ProviderScope(child: UstanomiApp()));
  }, (Object error, StackTrace stack) {
    debugPrint('Uncaught: $error');
    unawaited(crashReporter.report('zone', error, stack));
  });
}
