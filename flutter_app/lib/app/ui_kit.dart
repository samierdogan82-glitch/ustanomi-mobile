import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Meaning of a status, never carried by colour alone: every tone has an
/// icon too (colour-blind users, screen readers via the label).
enum StatusTone {
  neutral(UstanomiTokens.textMuted, Icons.radio_button_unchecked_rounded),
  info(UstanomiTokens.info, Icons.info_outline_rounded),
  progress(UstanomiTokens.accentAmber, Icons.timelapse_rounded),
  success(UstanomiTokens.accentSecondary, Icons.check_circle_outline_rounded),
  warning(UstanomiTokens.accentAmber, Icons.error_outline_rounded),
  danger(UstanomiTokens.accentCoral, Icons.cancel_outlined);

  const StatusTone(this.darkColor, this.icon);

  /// The dark-theme colour; widgets use [of] so it reads on both themes.
  final Color darkColor;
  final IconData icon;

  /// This tone in the current theme.
  Color of(BuildContext context) => switch (this) {
        StatusTone.neutral => context.colors.textMuted,
        StatusTone.info => Theme.of(context).brightness == Brightness.dark
            ? UstanomiTokens.info
            : context.colors.accentPrimary,
        StatusTone.progress || StatusTone.warning => context.colors.amberText,
        StatusTone.success => context.colors.accentSecondary,
        StatusTone.danger => context.colors.accentCoral,
      };
}

/// Small status pill: icon + label on a tinted background.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label,
      {super.key, this.tone = StatusTone.neutral, this.icon});

  final String label;
  final StatusTone tone;

  /// Overrides the tone's default icon.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final Color c = tone.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(icon ?? tone.icon, size: 14, color: c),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: c)),
        ),
      ]),
    );
  }
}

/// What an empty list means and what to do next.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Inside a tab or a card: less vertical space.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: UstanomiTokens.space6,
          vertical:
              compact ? UstanomiTokens.space6 : UstanomiTokens.space8 * 2),
      child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Container(
          width: compact ? 56 : 72,
          height: compact ? 56 : 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.accentAmber.withValues(alpha: 0.12),
            border: Border.all(
                color: context.colors.accentAmber.withValues(alpha: 0.3)),
          ),
          child: Icon(icon,
              size: compact ? 26 : 32, color: context.colors.amberText),
        ),
        const SizedBox(height: UstanomiTokens.space4),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        if (message != null) ...<Widget>[
          const SizedBox(height: UstanomiTokens.space2),
          Text(message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: context.colors.textMuted, fontSize: 14, height: 1.45)),
        ],
        if (actionLabel != null && onAction != null) ...<Widget>[
          const SizedBox(height: UstanomiTokens.space4),
          FilledButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ]),
    );
  }
}

/// Section title with an optional trailing action ("Tümü").
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title,
      {super.key, this.actionLabel, this.onAction, this.padding});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding ??
            const EdgeInsets.fromLTRB(
                UstanomiTokens.space4,
                UstanomiTokens.space6,
                UstanomiTokens.space2,
                UstanomiTokens.space2),
        child: Row(children: <Widget>[
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2)),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ]),
      );
}

/// A shortcut card: where something lives and how much is waiting there.
/// Two of them sit side by side on the profile and the inbox.
class ShortcutTile extends StatelessWidget {
  const ShortcutTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.badge = 0,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Unread / waiting count; 0 hides the badge and shows a chevron.
  final int badge;

  /// Accent of the icon; the theme's amber when not given.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color color = this.color ?? context.colors.amberText;
    return Semantics(
      button: true,
      label: badge > 0 ? '$title, $badge yeni' : title,
      child: Material(
        color: context.colors.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
          side: BorderSide(color: context.colors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.16),
                      ),
                      child: Icon(icon, size: 20, color: color),
                    ),
                    const Spacer(),
                    if (badge > 0)
                      Badge(
                          label: Text(badge > 99 ? '99+' : '$badge'),
                          backgroundColor: context.colors.accentCoral)
                    else
                      Icon(Icons.chevron_right_rounded,
                          color: context.colors.textMuted),
                  ]),
                  const SizedBox(height: 12),
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 14.5)),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.colors.textMuted,
                            fontSize: 12.5,
                            height: 1.35)),
                  ],
                ]),
          ),
        ),
      ),
    );
  }
}
