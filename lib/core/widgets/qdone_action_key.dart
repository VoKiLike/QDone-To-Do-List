import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';

/// The create key's smaller companion: separate inset for the glyph, a
/// painted shoulder, and an independent type field. The surface yields when
/// held but its tap target and adjacent controls stay put.
class QDoneActionKey extends StatelessWidget {
  const QDoneActionKey({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
    this.iconOnly = false,
    this.danger = false,
    this.inviteOnMount = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool iconOnly;
  final bool danger;
  final bool inviteOnMount;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final shape = QDoneShape.of(
      context,
      radius: iconOnly ? 12 : 17,
      cut: iconOnly ? 10 : 16,
    );
    final motion = !MediaQuery.disableAnimationsOf(context);
    final accent = danger
        ? (t.isLight ? const Color(0xffa62943) : const Color(0xffff9aab))
        : t.primary;
    final enabled = onPressed != null;
    final darkKey = enabled && primary && t.isLight;
    final text = enabled
        ? (darkKey ? const Color(0xfffbfaf7) : t.foreground)
        : t.subdued.withValues(alpha: .64);
    final bed = darkKey ? const Color(0xff222224) : t.surface;
    final shoulder = darkKey
        ? const Color(0xff3a3a3c)
        : Color.alphaBlend(
            accent.withValues(alpha: primary ? .2 : .055),
            t.elevatedSurface,
          );

    // Optional form affordance: only the inset glyph moves. Its label, hit
    // target and surrounding layout remain usable from the very first frame.
    Widget glyph = Icon(icon, size: 20, color: darkKey ? bed : accent);
    if (inviteOnMount && motion && enabled && !iconOnly) {
      glyph = TweenAnimationBuilder<double>(
        key: const ValueKey('qdone-key-invitation'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (_, value, child) => Transform.translate(
          offset: Offset(-3.0 * (1 - value), 0),
          child: Transform.scale(scale: .84 + .16 * value, child: child),
        ),
        child: glyph,
      );
    }

    final key = Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: QDoneTapFeedback(
        onTap: onPressed,
        customBorder: shape,
        duration: const Duration(milliseconds: 105),
        builder: (context, pressed) {
          final edge = pressed
              ? (darkKey ? Colors.white : accent)
              : (darkKey
                    ? const Color(0xff666667)
                    : (primary ? accent.withValues(alpha: .70) : t.line));
          final cap = darkKey
              ? const Color(0xfff3f2ed)
              : Color.alphaBlend(
                  accent.withValues(alpha: pressed ? .33 : .18),
                  bed,
                );
          return AnimatedScale(
            duration: motion
                ? Duration(milliseconds: pressed ? 70 : 150)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            scale: pressed && motion ? .97 : 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: shape.copyWith(
                  side: BorderSide(color: edge, width: pressed ? 1.65 : 1.1),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    pressed
                        ? Color.alphaBlend(
                            text.withValues(alpha: .13),
                            shoulder,
                          )
                        : shoulder,
                    bed,
                  ],
                ),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: iconOnly ? 48 : 52,
                  minWidth: 48,
                ),
                child: iconOnly
                    ? Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Icon(
                          icon,
                          size: 21,
                          color: danger && enabled ? accent : text,
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          7,
                          7,
                          15,
                          7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: cap,
                                borderRadius: BorderRadius.circular(
                                  t.isLight ? 5 : 10,
                                ),
                              ),
                              child: SizedBox.square(
                                dimension: 34,
                                child: glyph,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                label,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(
                                      color: text,
                                      fontWeight: FontWeight.w700,
                                      height: 1.16,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
    return iconOnly
        ? Tooltip(message: label, excludeFromSemantics: true, child: key)
        : key;
  }
}
