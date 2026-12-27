import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';

/// One focus target and one activation path; a held navigation row gains a
/// directional wash, without moving the label or delaying the route push.
class QDoneSettingsEntry extends StatelessWidget {
  const QDoneSettingsEntry({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
  });

  final Widget leading, trailing;
  final String title, subtitle;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final shape = QDoneShape.of(context, radius: 14, cut: 17);
    final ink = AppColors.primaryFor(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final tile = ExcludeSemantics(
      child: ListTile(
        contentPadding: padding,
        leading: leading,
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: trailing,
      ),
    );
    return Semantics(
      button: true,
      label: title,
      hint: subtitle,
      child: QDoneTapFeedback(
        onTap: onTap,
        customBorder: shape,
        hoverColor: ink.withValues(alpha: .085),
        builder: (_, held) => Stack(
          children: [
            Positioned.fill(
              child: AnimatedOpacity(
                // Paint on the very first pointer frame. A drag/cancel releases
                // the wash without sending the user to the destination.
                opacity: held ? 1 : 0,
                duration: held || still
                    ? Duration.zero
                    : const Duration(milliseconds: 145),
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: shape,
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [
                        ink.withValues(alpha: .17),
                        ink.withValues(alpha: .065),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            tile,
          ],
        ),
      ),
    );
  }
}

/// Let ChoiceChip own its gesture/selected semantics. Supply transient tints
/// in the current palette without changing its resting or disabled appearance.
WidgetStateProperty<Color?> qDoneChoiceInk(BuildContext context) {
  final theme = Theme.of(context);
  final ink = AppColors.primaryFor(context);
  return WidgetStateProperty.resolveWith((states) {
    final base = states.contains(WidgetState.selected)
        ? theme.chipTheme.selectedColor ?? theme.colorScheme.secondaryContainer
        : theme.chipTheme.backgroundColor ?? theme.colorScheme.surface;
    if (states.contains(WidgetState.disabled)) {
      return states.contains(WidgetState.selected)
          ? base
          : theme.chipTheme.disabledColor ?? base;
    }
    final strength = states.contains(WidgetState.pressed)
        ? .19
        : states.contains(WidgetState.focused)
        ? .13
        : states.contains(WidgetState.hovered)
        ? .09
        : 0.0;
    if (strength == 0) return base;
    return Color.alphaBlend(ink.withValues(alpha: strength), base);
  });
}

/// Native toggles, slider and refresh controls keep their gesture recognizers
/// (including dragging the thumb). Their ink needs a Material *above* the
/// opaque glass panel, or the row highlight is painted behind the card.
class QDoneSettingsInkSurface extends StatelessWidget {
  const QDoneSettingsInkSurface({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = AppColors.primaryFor(context);
    return Theme(
      data: theme.copyWith(
        splashFactory: MediaQuery.disableAnimationsOf(context)
            ? NoSplash.splashFactory
            : InkRipple.splashFactory,
        highlightColor: ink.withValues(alpha: .12),
        hoverColor: ink.withValues(alpha: .085),
        focusColor: ink.withValues(alpha: .12),
        splashColor: ink.withValues(alpha: .09),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
