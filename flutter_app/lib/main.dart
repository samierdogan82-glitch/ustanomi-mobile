import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/network/retry_policy.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Portrait-only product; the layouts are not designed for landscape.
  SystemChrome.setPreferredOrientations(
      <DeviceOrientation>[DeviceOrientation.portraitUp]);
  runApp(const ProviderScope(retry: apiRetry, child: UstanomiApp()));
}
