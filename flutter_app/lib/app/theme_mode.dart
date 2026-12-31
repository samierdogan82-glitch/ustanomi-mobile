import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session/session_store.dart';
import 'theme.dart';

/// UST-150 Ekran 010 — Görünüm: Sistem / Açık / Koyu.

const String kThemeModeKey = 'ui.theme_mode';

/// The light theme and the "Görünüm" setting.
final Provider<bool> lightThemeAvailableProvider =
    Provider<bool>((Ref ref) => true);

const Map<ThemeMode, String> kThemeModeLabels = <ThemeMode, String>{
  ThemeMode.system: 'Sistem ayarı',
  ThemeMode.light: 'Açık',
  ThemeMode.dark: 'Koyu',
};

const Map<ThemeMode, String> _kSheetLabels = <ThemeMode, String>{
  ThemeMode.system: 'Cihaz ayarını kullan',
  ThemeMode.light: 'Açık görünüm',
  ThemeMode.dark: 'Koyu görünüm',
};

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.light;

  /// Startup: bring back the saved choice (light warm-cream when nothing was chosen).
  Future<void> load() async {
    if (!ref.read(lightThemeAvailableProvider)) return;
    final String? saved =
        await ref.read(sessionStoreProvider).read(kThemeModeKey);
    state = ThemeMode.values.firstWhere((ThemeMode m) => m.name == saved,
        orElse: () => ThemeMode.light);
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
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: context.colors.bgSurface,
        builder: (BuildContext sheet) => _ThemePickerSheet(
          initial: mode,
          onSave: (ThemeMode m) => ref.read(themeModeProvider.notifier).set(m),
        ),
      ),
    );
  }
}

class _ThemePickerSheet extends StatefulWidget {
  const _ThemePickerSheet({required this.initial, required this.onSave});
  final ThemeMode initial;
  final ValueChanged<ThemeMode> onSave;

  @override
  State<_ThemePickerSheet> createState() => _ThemePickerSheetState();
}

class _ThemePickerSheetState extends State<_ThemePickerSheet> {
  late ThemeMode _pending = widget.initial;

  IconData _iconFor(ThemeMode m) => switch (m) {
        ThemeMode.system => Icons.phone_android_outlined,
        ThemeMode.light => Icons.wb_sunny_outlined,
        ThemeMode.dark => Icons.nightlight_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Görünüm',
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Medya izlerken arka plan koyu kalır.',
                style: TextStyle(color: c.textMuted)),
            const SizedBox(height: 14),
            for (final ThemeMode m in ThemeMode.values) ...<Widget>[
              ListTile(
                key: Key('theme-mode-${m.name}'),
                leading: m == _pending
                    ? CircleAvatar(
                        radius: 13,
                        backgroundColor: c.accentSecondary,
                        child: const Icon(Icons.check,
                            size: 16, color: Colors.white),
                      )
                    : Icon(_iconFor(m), color: c.amberText),
                title: Text(_kSheetLabels[m]!,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  setState(() => _pending = m);
                  widget.onSave(m);
                  Navigator.of(context).pop();
                },
              ),
              if (m != ThemeMode.dark)
                Divider(height: 1, color: c.borderSubtle),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                widget.onSave(_pending);
                Navigator.of(context).pop();
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: c.cta,
                foregroundColor: c.onCta,
                textStyle:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              child: const Text('Seçimi kaydet'),
            ),
          ],
        ),
      ),
    );
  }
}
