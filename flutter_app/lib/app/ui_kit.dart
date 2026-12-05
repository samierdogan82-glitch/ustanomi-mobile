import 'package:material_ui/material_ui.dart';

import '../core/ustanomi_domain.dart';
import '../features/feed/poster_image.dart';
import 'motion.dart';
import 'nav.dart';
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
              style: UstanomiType.labelM.copyWith(color: c)),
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
    this.color,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Inside a tab or a card: less vertical space.
  final bool compact;

  /// Tint of the icon badge; the theme's amber when not given.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color fill = color ?? context.colors.accentAmber;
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
            color: fill.withValues(alpha: 0.12),
            border: Border.all(color: fill.withValues(alpha: 0.3)),
          ),
          child: Icon(icon,
              size: compact ? 26 : 32,
              color: color ?? context.colors.amberText),
        ),
        const SizedBox(height: UstanomiTokens.space4),
        Text(title, textAlign: TextAlign.center, style: UstanomiType.titleM),
        if (message != null) ...<Widget>[
          const SizedBox(height: UstanomiTokens.space2),
          Text(message!,
              textAlign: TextAlign.center,
              style:
                  UstanomiType.bodyM.copyWith(color: context.colors.textMuted)),
        ],
        if (actionLabel != null && onAction != null) ...<Widget>[
          const SizedBox(height: UstanomiTokens.space4),
          AppButton(actionLabel!, onPressed: onAction),
        ],
      ]),
    );
  }
}

/// A load that failed: what happened and one way out. Announced to screen
/// readers when it appears.
class ErrorState extends StatelessWidget {
  const ErrorState(
      {super.key, this.message, this.onRetry, this.compact = false});

  /// What went wrong, in the user's words; a general line when not given.
  final String? message;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: EmptyState(
          icon: Icons.error_outline_rounded,
          title: 'Bir şey ters gitti',
          message: message ?? 'Biraz sonra tekrar dene.',
          actionLabel: 'Tekrar dene',
          onAction: onRetry,
          compact: compact,
          color: context.colors.danger,
        ),
      );
}

/// No connection: said apart from an error, because the way out is the
/// user's own network.
class OfflineState extends StatelessWidget {
  const OfflineState({super.key, this.onRetry, this.compact = false});

  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: EmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Bağlantı yok',
          message: 'İnternetini kontrol edip tekrar dene.',
          actionLabel: 'Tekrar dene',
          onAction: onRetry,
          compact: compact,
          color: context.colors.textMuted,
        ),
      );
}

/// Placeholder for one [AppListRow] while a list loads: same height, an
/// avatar circle and two lines.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: UstanomiTokens.space5,
            vertical: UstanomiTokens.space3,
          ),
          child: Row(children: <Widget>[
            ShimmerBox(width: 48, height: 48, radius: 24),
            SizedBox(width: UstanomiTokens.space3),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ShimmerBox(width: 160),
                  SizedBox(height: UstanomiTokens.space2),
                  ShimmerBox(height: 12),
                ],
              ),
            ),
          ]),
        ),
      );
}

/// The body of a bottom sheet: grab handle, an optional title with a close
/// button (a sheet must close without a swipe), then [child]. It keeps clear
/// of the keyboard and the system gesture area.
class AppSheet extends StatelessWidget {
  const AppSheet({super.key, required this.child, this.title});

  final Widget child;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    return SafeArea(
      top: false,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: UstanomiTokens.space3),
                decoration: ShapeDecoration(
                    shape: const StadiumBorder(), color: c.outline),
              ),
            ),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(UstanomiTokens.space5,
                    UstanomiTokens.space2, UstanomiTokens.space2, 0),
                child: Row(children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: UstanomiType.titleL),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kapat',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ]),
              ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    UstanomiTokens.space5,
                    UstanomiTokens.space3,
                    UstanomiTokens.space5,
                    UstanomiTokens.space5),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [AppSheet] over everything, the bottom bar included (root
/// navigator), sized to its content.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
}) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext context) =>
          AppSheet(title: title, child: builder(context)),
    );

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
              child: Text(title, style: UstanomiType.titleL),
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
                      style: UstanomiType.labelL),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UstanomiType.caption
                            .copyWith(color: context.colors.textMuted)),
                  ],
                ]),
          ),
        ),
      ),
    );
  }
}

/// What a button is for. One [primary] per screen; [danger] only for an
/// action that cannot be undone.
enum AppButtonKind { primary, secondary, text, danger }

/// The app's button: a pill, 52 high, with an optional icon and a busy
/// state that blocks a second tap.
class AppButton extends StatelessWidget {
  const AppButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = AppButtonKind.primary,
    this.icon,
    this.loading = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonKind kind;
  final IconData? icon;

  /// Shows a spinner in place of the icon and ignores taps.
  final bool loading;

  /// Fills the available width.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final VoidCallback? tap = loading ? null : onPressed;
    final Widget child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (loading)
          Builder(
            builder: (BuildContext context) => SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: DefaultTextStyle.of(context).style.color,
              ),
            ),
          )
        else if (icon != null)
          Icon(icon, size: 20),
        if (loading || icon != null)
          const SizedBox(width: UstanomiTokens.space2),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: loading ? '$label, yükleniyor' : null,
          ),
        ),
      ],
    );
    final Widget button = switch (kind) {
      AppButtonKind.primary => FilledButton(onPressed: tap, child: child),
      AppButtonKind.secondary => FilledButton(
          onPressed: tap,
          style: FilledButton.styleFrom(
            backgroundColor: c.bgElevated,
            foregroundColor: c.textPrimary,
          ),
          child: child,
        ),
      AppButtonKind.text => TextButton(onPressed: tap, child: child),
      AppButtonKind.danger => FilledButton(
          onPressed: tap,
          style: FilledButton.styleFrom(
            backgroundColor: c.danger,
            foregroundColor: c.bgSurface,
          ),
          child: child,
        ),
    };
    return Pressable(
      child: expand ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}

/// A surface for one group of content: edgeless, large corners, a soft warm
/// shadow on light and a lighter surface on dark.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(UstanomiTokens.space5),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(UstanomiTokens.radiusLg);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: Theme.of(context).brightness == Brightness.light
            ? UstanomiTokens.shadowCard
            : null,
      ),
      child: Material(
        color: context.colors.bgSurface,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// One row of a list: 72 high at least, no divider. A row that can be
/// tapped shows a chevron unless [trailing] is given.
class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final Widget? end = trailing ??
        (onTap == null
            ? null
            : Icon(Icons.chevron_right_rounded, color: c.textMuted));
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(UstanomiTokens.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: UstanomiTokens.space5,
              vertical: UstanomiTokens.space3,
            ),
            child: Row(children: <Widget>[
              if (leading != null) ...<Widget>[
                leading!,
                const SizedBox(width: UstanomiTokens.space3),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UstanomiType.titleM),
                    if (subtitle != null)
                      Text(subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              UstanomiType.bodyM.copyWith(color: c.textMuted)),
                  ],
                ),
              ),
              if (end != null) ...<Widget>[
                const SizedBox(width: UstanomiTokens.space2),
                end,
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// A text field with its label above it: the field itself is an edgeless
/// fill, so the label is what marks it out on a light background.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.errorText,
    this.keyboardType,
    this.onChanged,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? errorText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ExcludeSemantics(
          child: Text(label,
              style: UstanomiType.labelM
                  .copyWith(color: context.colors.textMuted)),
        ),
        const SizedBox(height: UstanomiTokens.space2),
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            onChanged: onChanged,
            maxLines: maxLines,
            enabled: enabled,
            style: UstanomiType.bodyL,
            decoration: InputDecoration(hintText: hint, errorText: errorText),
          ),
        ),
      ],
    );
  }
}

/// A pill that is on or off. On is the amber fill plus a check mark, so the
/// state never rests on colour alone; the touch target is 48 high.
class AppChip extends StatelessWidget {
  const AppChip(
    this.label, {
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: onSelected,
        showCheckmark: true,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );
}

/// How many are waiting: hidden at 0, "99+" above 99.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Semantics(
      label: '$count yeni',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: context.colors.danger,
          ),
          child: Text(
            count > 99 ? '99+' : '$count',
            textAlign: TextAlign.center,
            style:
                UstanomiType.labelM.copyWith(color: context.colors.bgSurface),
          ),
        ),
      ),
    );
  }
}

/// A price in kuruş, written by the one money formatter; [note] is a quiet
/// qualifier after it ("başlayan fiyat").
class PriceText extends StatelessWidget {
  const PriceText(this.amountKurus, {super.key, this.note});

  final int amountKurus;
  final String? note;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: <InlineSpan>[
          TextSpan(
              text: UstanomiDomain.formatMoneyFromKurus(amountKurus),
              style: UstanomiType.price),
          if (note != null)
            TextSpan(
                text: ' $note',
                style: UstanomiType.caption
                    .copyWith(color: context.colors.textMuted)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

/// A star, the average and how many reviews it rests on; "Yeni" when there
/// are none yet.
class RatingLabel extends StatelessWidget {
  const RatingLabel({super.key, required this.rating, required this.count});

  final double rating;
  final int count;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    if (count <= 0) {
      return Text('Yeni',
          style: UstanomiType.labelM.copyWith(color: c.textMuted));
    }
    final String value = rating.toStringAsFixed(1).replaceAll('.', ',');
    return Semantics(
      label: '5 üzerinden $value, $count değerlendirme',
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          Icon(Icons.star_rounded, size: 18, color: c.primary),
          const SizedBox(width: UstanomiTokens.space1),
          Text(value, style: UstanomiType.labelL),
          const SizedBox(width: UstanomiTokens.space1),
          Text('($count)',
              style: UstanomiType.caption.copyWith(color: c.textMuted)),
        ]),
      ),
    );
  }
}

/// An icon on its own: a round tonal ground, a 48 target and a tooltip that
/// is also its screen-reader name.
class AppIconButton extends StatelessWidget {
  const AppIconButton(this.icon,
      {super.key, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      );
}

/// The top bar of a pushed page: a back arrow that always leads somewhere
/// (the previous page, or home when the page was opened from a link), the
/// title and up to a few actions. Tab roots pass `showBack: false`.
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({
    super.key,
    required this.title,
    this.actions,
    this.showBack = true,
    this.bottom,
  });

  final String title;
  final List<Widget>? actions;
  final bool showBack;

  /// Usually [AppTabs].
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) => AppBar(
        automaticallyImplyLeading: false,
        leading: showBack
            ? IconButton(
                tooltip: 'Geri',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => goBackOrHome(context),
              )
            : null,
        titleSpacing: showBack ? 0 : UstanomiTokens.space5,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
        bottom: bottom,
      );
}

/// Text tabs under a top bar. Up to three share the width; more scroll from
/// the start so no label is squeezed.
class AppTabs extends StatelessWidget implements PreferredSizeWidget {
  const AppTabs(this.labels, {super.key, this.controller, this.onTap});

  final List<String> labels;

  /// The enclosing [DefaultTabController] when not given.
  final TabController? controller;
  final ValueChanged<int>? onTap;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    final bool scroll = labels.length > 3;
    return TabBar(
      controller: controller,
      onTap: onTap,
      isScrollable: scroll,
      tabAlignment: scroll ? TabAlignment.start : TabAlignment.fill,
      tabs: <Widget>[for (final String l in labels) Tab(text: l)],
    );
  }
}

/// A cover or thumbnail with rounded corners. A missing or broken image is
/// a quiet tile with [icon], in the theme's colours. Give [aspectRatio], or
/// [width] and [height].
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.aspectRatio,
    this.radius = UstanomiTokens.radiusMd,
    this.icon = Icons.image_outlined,
    this.semanticLabel,
  });

  final String? url;
  final double? width;
  final double? height;
  final double? aspectRatio;
  final double radius;
  final IconData icon;

  /// What the picture shows; without it the image is decoration.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final UstanomiColors c = context.colors;
    final Widget image = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: PosterImage(
        url: url,
        fallback: ColoredBox(
          color: c.bgElevated,
          child: Center(child: Icon(icon, color: c.textMuted)),
        ),
      ),
    );
    final Widget sized = aspectRatio != null
        ? AspectRatio(aspectRatio: aspectRatio!, child: image)
        : SizedBox(width: width, height: height, child: image);
    return semanticLabel == null
        ? ExcludeSemantics(child: sized)
        : Semantics(image: true, label: semanticLabel, child: sized);
  }
}
