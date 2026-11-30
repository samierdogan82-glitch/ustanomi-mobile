import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_client.dart';
import 'theme.dart';

/// True in a release build. Tests override it to exercise the gate.
final Provider<bool> isReleaseBuildProvider =
    Provider<bool>((Ref ref) => kReleaseMode);

/// A release build without `USTANOMI_API_BASE` must never run on demo data:
/// a store build that silently shows fake pros would be a real incident.
/// Debug/profile builds and tests keep the demo repositories.
final Provider<bool> serverGateBlocksProvider = Provider<bool>((Ref ref) =>
    ref.watch(isReleaseBuildProvider) &&
    !ref.watch(apiClientProvider).isConfigured);

/// Full-screen stop page shown instead of the app when the gate blocks.
class ServerNotConfiguredPage extends StatelessWidget {
  const ServerNotConfiguredPage({super.key});

  static const String title = 'Sunucu yapılandırılmadı';

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: UstanomiTokens.bgPrimary,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.cloud_off_rounded,
                    size: 64, color: UstanomiTokens.accentAmber),
                const SizedBox(height: 20),
                Text(title,
                    textAlign: TextAlign.center,
                    style: text.headlineSmall
                        ?.copyWith(color: UstanomiTokens.textPrimary)),
                const SizedBox(height: 12),
                Text(
                  'Bu sürüm bir sunucu adresi olmadan derlendi. '
                  'Lütfen uygulamayı mağazadan güncelleyin ya da destek ile iletişime geçin.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium
                      ?.copyWith(color: UstanomiTokens.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
