import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AppBar `leading` for screens that can be opened from a notification or a
/// shared link: the normal back arrow when there is history, otherwise a home
/// button so the user is never stuck.
/// Tap handler for a custom back arrow: pops when there is history,
/// otherwise goes home. (Calling [backOrHome] from `onPressed` only built a
/// widget and did nothing — that bug stranded six screens.)
void goBackOrHome(BuildContext context) {
  final NavigatorState nav = Navigator.of(context);
  if (nav.canPop()) {
    nav.pop();
  } else {
    context.go('/feed');
  }
}

Widget? backOrHome(BuildContext context) => Navigator.of(context).canPop()
    ? null
    : IconButton(
        tooltip: 'Ana sayfa',
        icon: const Icon(Icons.home_outlined),
        onPressed: () => context.go('/feed'),
      );
