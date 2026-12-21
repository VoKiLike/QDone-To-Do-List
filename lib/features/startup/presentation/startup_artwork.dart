import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const qdoneStartupInk = Color(0xFF171719);

ImageProvider? startupPhoto(BuildContext context, String? path) {
  if (kIsWeb || path == null || path.isEmpty) return null;
  final view = MediaQuery.sizeOf(context);
  final ratio = MediaQuery.devicePixelRatioOf(context);
  return ResizeImage(
    FileImage(File(path)),
    width: (view.width * ratio).clamp(1, 1440).round(),
    height: (view.height * ratio).clamp(1, 2400).round(),
    policy: ResizeImagePolicy.fit,
  );
}

/// The same artwork is used on startup and in the settings preview. No text is
/// overlaid on personal photos, and a missing file always has a brand fallback.
class StartupArtwork extends StatelessWidget {
  const StartupArtwork({
    super.key,
    this.photo,
    this.animate = false,
    this.markWidth = 96,
    this.onPhotoFrame,
    this.onPhotoError,
  });

  final ImageProvider? photo;
  final bool animate;
  final double markWidth;
  final VoidCallback? onPhotoFrame;
  final VoidCallback? onPhotoError;

  @override
  Widget build(BuildContext context) {
    Widget mark = Image.asset(
      'assets/images/qbix_q.png',
      width: markWidth,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      mark = TweenAnimationBuilder<double>(
        tween: Tween(begin: .95, end: 1),
        curve: Curves.easeOutCubic,
        duration: const Duration(milliseconds: 320),
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: mark,
      );
    }
    return ColoredBox(
      color: qdoneStartupInk,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: mark),
          if (photo != null)
            Image(
              image: photo!,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, _) {
                if (frame == null) return const SizedBox.shrink();
                if (onPhotoFrame != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onPhotoFrame!(),
                  );
                }
                if (!animate || MediaQuery.disableAnimationsOf(context)) {
                  return child;
                }
                return ClipRect(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(photo),
                    tween: Tween(begin: 1.0, end: 1.04),
                    duration: const Duration(milliseconds: 3900),
                    curve: Curves.easeInOutSine,
                    builder: (_, scale, still) =>
                        Transform.scale(scale: scale, child: still),
                    child: RepaintBoundary(child: child),
                  ),
                );
              },
              errorBuilder: (_, _, _) {
                if (onPhotoError != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onPhotoError!(),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
        ],
      ),
    );
  }
}
