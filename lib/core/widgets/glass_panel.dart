import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 28,
    this.opacity = 0.12,
    this.borderOpacity = 0.16,
    this.blurSigma = 18,
    this.shadowBlurRadius = 24,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double opacity;
  final double borderOpacity;
  final double blurSigma;
  final double shadowBlurRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final surfaceColor = AppColors.surface(context);
    final tapAccent = AppColors.primaryFor(context);
    final radius = BorderRadius.circular(borderRadius);
    final classic = context.isClassicQDone;

    Widget buildPanel(bool tapped) {
      // Flat, cut-corner plates echo the + Задача key without putting
      // borders around every inner row. An inert panel has no ticker, clip,
      // shadow blur or implicit animation and can be retained as a picture.
      final shape = QDoneShape.adapt(
        context,
        radius: classic ? borderRadius : borderRadius * .78,
        cut: borderRadius * .90,
        monochrome: BeveledRectangleBorder(
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(3),
            topRight: Radius.circular((borderRadius * .48).clamp(4.0, 15.0)),
            bottomLeft: Radius.circular(isLight ? 3 : 7),
            bottomRight: const Radius.circular(3),
          ),
          side: BorderSide(
            color: tapped
                ? tapAccent
                : AppColors.line(context).withValues(
                    alpha: isLight ? .67 : (borderOpacity + .25).clamp(0, 1),
                  ),
          ),
        ),
      );
      final decoration = ShapeDecoration(
        shape: shape,
        color: Color.alphaBlend(
          tapAccent.withValues(alpha: tapped ? .08 : 0),
          surfaceColor.withValues(
            alpha: classic ? (isLight ? .96 : .84) : (isLight ? .98 : .93),
          ),
        ),
      );
      final content = Padding(padding: padding, child: child);
      if (onTap == null) {
        return DecoratedBox(decoration: decoration, child: content);
      }
      return AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
        decoration: decoration,
        child: content,
      );
    }

    if (onTap == null) {
      return buildPanel(false);
    }
    return QDoneTapFeedback(
      onTap: onTap,
      borderRadius: radius,
      builder: (context, tapped) => buildPanel(tapped),
    );
  }
}
