import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

class FloatingNavItem {
  const FloatingNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Rounded bar that floats above the bottom edge. A pill slides behind the
/// selected tab; the centre slot is a gradient action button (not a tab).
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
    final Duration slide = Motion.of(context, Motion.base);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: UstanomiTokens.space2),
      child: Container(
        height: height,
        margin: const EdgeInsets.fromLTRB(UstanomiTokens.space4,
            UstanomiTokens.space2, UstanomiTokens.space4, 0),
        decoration: BoxDecoration(
          color: UstanomiTokens.bgSurface,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: UstanomiTokens.borderSubtle),
          boxShadow: const <BoxShadow>[
            BoxShadow(
                color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
        child: LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
          final double slot = c.maxWidth / 5;
          // Visual slot of the selected tab (action button sits in slot 2).
          final int visual =
              selectedIndex < 2 ? selectedIndex : selectedIndex + 1;
          return Stack(children: <Widget>[
            AnimatedPositioned(
              duration: slide,
              curve: Motion.enter,
              left: visual * slot + 8,
              top: 7,
              width: slot - 16,
              height: height - 14,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: UstanomiTokens.accentAmber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(children: <Widget>[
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
          ]);
        }),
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
      label: item.label,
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
                AnimatedSwitcher(
                  duration: Motion.of(context, Motion.fast),
                  transitionBuilder: (Widget child, Animation<double> a) =>
                      ScaleTransition(scale: a, child: child),
                  child: Icon(
                    selected ? item.selectedIcon : item.icon,
                    key: ValueKey<bool>(selected),
                    size: 22,
                    color: selected
                        ? UstanomiTokens.accentAmber
                        : UstanomiTokens.textMuted,
                  ),
                ),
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
                            ? UstanomiTokens.textPrimary
                            : UstanomiTokens.textMuted)),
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
            scale: 0.9,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                onTap();
              },
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: UstanomiTokens.brandGradient,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: UstanomiTokens.accentCoral.withValues(alpha: 0.45),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded,
                    color: Colors.white, size: 30),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
