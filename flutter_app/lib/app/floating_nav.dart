import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';
import 'ui_kit.dart';

class FloatingNavItem {
  const FloatingNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badge = 0,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Unread / waiting count on the tab's icon; 0 shows nothing.
  final int badge;
}

/// The bottom bar: flat, edge to edge, on the bottom edge (the name is from
/// when it floated as a rounded pill). The selected tab is shown by colour;
/// the centre slot is a gradient action button (not a tab). Colours come
/// from the theme, so the bar follows light and dark.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.onAction,
    this.actionTooltip = 'Video paylaş',
  }) : assert(items.length == 4);

  /// Four tabs: two left and two right of the action button.
  final List<FloatingNavItem> items;
  final int selectedIndex; // 0..3
  final ValueChanged<int> onSelect;
  final VoidCallback onAction;
  final String actionTooltip;

  static const double height = 64;

  @override
  Widget build(BuildContext context) {
    // The surface runs under the system gesture area; the tabs stay above it.
    return Material(
      key: const Key('nav-bar'),
      color: context.colors.bgSurface,
      shape: Border(top: BorderSide(color: context.colors.borderSubtle)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Row(children: <Widget>[
            // Slot 2 is the action button; tabs 2 and 3 sit right of it.
            for (int i = 0; i < 5; i++)
              Expanded(
                child: i == 2
                    ? _ActionButton(onTap: onAction, tooltip: actionTooltip)
                    : _Tab(
                        item: items[i < 2 ? i : i - 1],
                        selected: (i < 2 ? i : i - 1) == selectedIndex,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onSelect(i < 2 ? i : i - 1);
                        },
                      ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.selected, required this.onTap});
  final FloatingNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.badge > 0 ? '${item.label}, ${item.badge} yeni' : item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          // Icon + label: an icon alone does not say where it goes.
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 24,
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: selected ? context.colors.cta : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Stack(clipBehavior: Clip.none, children: <Widget>[
                  AnimatedSwitcher(
                    duration: Motion.of(context, Motion.fast),
                    transitionBuilder: (Widget child, Animation<double> a) =>
                        ScaleTransition(scale: a, child: child),
                    child: Icon(
                      selected ? item.selectedIcon : item.icon,
                      key: ValueKey<bool>(selected),
                      size: 22,
                      color: selected
                          ? context.colors.amberText
                          : context.colors.textMuted,
                    ),
                  ),
                  PositionedDirectional(
                    top: -6,
                    start: 12,
                    child: CountBadge(item.badge),
                  ),
                ]),
                const SizedBox(height: 2),
                Text(item.label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected
                            ? context.colors.amberText
                            : context.colors.textMuted)),
              ]),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.onTap, required this.tooltip});
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Tooltip(
          message: tooltip,
          child: Pressable(
            scale: 0.92,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                onTap();
              },
              child: Container(
                width: 46,
                height: 38,
                decoration: BoxDecoration(
                  color: context.colors.cta,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.add_rounded,
                    color: context.colors.onCta, size: 24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
