import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AppBar `leading` for screens that can be opened from a notification or a
/// shared link: the normal back arrow when there is history, otherwise a home
/// button so the user is never stuck.
Widget? backOrHome(BuildContext context) => Navigator.of(context).canPop()
    ? null
    : IconButton(
        tooltip: 'Ana sayfa',
        icon: const Icon(Icons.home_outlined),
        onPressed: () => context.go('/feed'),
      );
