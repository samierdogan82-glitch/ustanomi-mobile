import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session/session_store.dart';

/// "Görünüm": Sistem / Açık / Koyu, remembered on the device.

const String kThemeModeKey = 'ui.theme_mode';

/// The light theme and the "Görünüm" setting. Off = the app stays dark and
/// the setting is not offered (kept as a switch for tests and emergencies).
final Provider<bool> lightThemeAvailableProvider =
    Provider<bool>((Ref ref) => true);

const Map<ThemeMode, String> kThemeModeLabels = <ThemeMode, String>{
  ThemeMode.system: 'Sistem ayarı',
  ThemeMode.light: 'Açık',
  ThemeMode.dark: 'Koyu',
};

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  /// Startup: bring back the saved choice (dark when nothing was chosen).
  Future<void> load() async {
    if (!ref.read(lightThemeAvailableProvider)) return;
    final String? saved =
        await ref.read(sessionStoreProvider).read(kThemeModeKey);
    state = ThemeMode.values.firstWhere((ThemeMode m) => m.name == saved,
        orElse: () => ThemeMode.dark);
  }

  Future<void> set(ThemeMode mode) async {
    if (!ref.read(lightThemeAvailableProvider)) return;
    state = mode;
    await ref.read(sessionStoreProvider).write(kThemeModeKey, mode.name);
  }
}

final NotifierProvider<ThemeModeController, ThemeMode> themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

/// Settings row; renders nothing while the light theme is switched off.
class ThemeModeTile extends ConsumerWidget {
  const ThemeModeTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(lightThemeAvailableProvider)) {
      return const SizedBox.shrink();
    }
    final ThemeMode mode = ref.watch(themeModeProvider);
    return ListTile(
      key: const Key('theme-mode-tile'),
      leading: const Icon(Icons.brightness_6_outlined),
      title: const Text('Görünüm'),
      subtitle: Text(kThemeModeLabels[mode]!),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (BuildContext sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
            for (final MapEntry<ThemeMode, String> m
                in kThemeModeLabels.entries)
              ListTile(
                key: Key('theme-mode-${m.key.name}'),
                title: Text(m.value),
                trailing: m.key == mode ? const Icon(Icons.check) : null,
                onTap: () {
                  ref.read(themeModeProvider.notifier).set(m.key);
                  Navigator.of(sheet).pop();
                },
              ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
  }
}
