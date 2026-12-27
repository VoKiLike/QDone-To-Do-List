import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';

/// The single blur is clipped; high contrast and reduced motion skip GPU sampling.
Future<T?> showKeeperSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: false,
  barrierColor: Colors.black54,
  backgroundColor: Colors.transparent,
  builder: (ctx) {
    final solid =
        MediaQuery.highContrastOf(ctx) || MediaQuery.disableAnimationsOf(ctx);
    final content = Material(
      key: const ValueKey('keeper-sheet-surface'),
      color: AppColors.elevatedSurface(ctx).withValues(alpha: solid ? 1 : .96),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              height: 4,
              width: 36,
              decoration: BoxDecoration(
                color: AppColors.subdued(ctx),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          Flexible(child: builder(ctx)),
        ],
      ),
    );
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: solid
          ? content
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
              child: content,
            ),
    );
  },
);
