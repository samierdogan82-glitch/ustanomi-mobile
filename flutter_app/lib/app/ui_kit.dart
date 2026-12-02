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

  const StatusTone(this.color, this.icon);
  final Color color;
  final IconData icon;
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
    final Color c = tone.color;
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
            color: UstanomiTokens.accentAmber.withValues(alpha: 0.12),
            border: Border.all(
                color: UstanomiTokens.accentAmber.withValues(alpha: 0.3)),
          ),
          child: Icon(icon,
              size: compact ? 26 : 32, color: UstanomiTokens.accentAmber),
        ),
        const SizedBox(height: UstanomiTokens.space4),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        if (message != null) ...<Widget>[
          const SizedBox(height: UstanomiTokens.space2),
          Text(message!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: UstanomiTokens.textMuted, fontSize: 14, height: 1.45)),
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
