import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qdone/features/startup/domain/startup_composition.dart';

const startupCaptionBacking = Color(0xB518191B);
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

/// Draw the unmodified copy with the exact same framing in the editor and at launch.
/// Nesting two aligned cover crops preserves the selected point at every zoom.
class StartupArtwork extends StatelessWidget {
  const StartupArtwork({
    super.key,
    this.photo,
    this.composition = const StartupComposition(),
    this.animate = false,
    this.markWidth = 96,
    this.onPhotoFrame,
    this.onPhotoError,
  });

  final ImageProvider? photo;
  final StartupComposition composition;
  final bool animate;
  final double markWidth;
  final VoidCallback? onPhotoFrame;
  final VoidCallback? onPhotoError;

  @override
  Widget build(BuildContext context) {
    final moving = animate && !MediaQuery.disableAnimationsOf(context);
    final alignment = Alignment(composition.x * 2 - 1, composition.y * 2 - 1);
    Widget mark = Image.asset(
      'assets/images/qbix_q.png',
      width: markWidth,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    if (moving) {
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
              alignment: alignment,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              frameBuilder: (context, child, frame, _) {
                if (frame == null) return const SizedBox.shrink();
                if (onPhotoFrame != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onPhotoFrame!(),
                  );
                }
                final image = ClipRect(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      return OverflowBox(
                        alignment: alignment,
                        minWidth: bounds.maxWidth * composition.zoom,
                        maxWidth: bounds.maxWidth * composition.zoom,
                        minHeight: bounds.maxHeight * composition.zoom,
                        maxHeight: bounds.maxHeight * composition.zoom,
                        child: child,
                      );
                    },
                  ),
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!moving)
                      image
                    else
                      ClipRect(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(photo),
                          tween: Tween(begin: 1, end: 1.04),
                          duration: const Duration(milliseconds: 3900),
                          curve: Curves.easeInOutSine,
                          builder: (_, scale, still) => Transform.scale(
                            scale: scale,
                            alignment: alignment,
                            child: still,
                          ),
                          child: RepaintBoundary(child: image),
                        ),
                      ),
                    if (composition.phrase.trim().isNotEmpty)
                      _Caption(composition),
                  ],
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

class _Caption extends StatelessWidget {
  const _Caption(this.framing);
  final StartupComposition framing;
  @override
  Widget build(BuildContext context) {
    final caption = framing.phrase.trim();
    final device = MediaQuery.sizeOf(context);
    final insets = MediaQuery.viewPaddingOf(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        // Preview rendering is scaled proportionally to the actual display.
        final unit = math.min(
          bounds.maxWidth / device.width,
          bounds.maxHeight / device.height,
        );
        final x = framing.position.x, y = framing.position.y;
        final size =
            math.min(device.width, device.height) *
            (framing.font == StartupFont.caveat ? .09 : .068);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20 * unit,
            (insets.top + 20) * unit,
            20 * unit,
            (insets.bottom + 84) * unit,
          ),
          child: Align(
            alignment: Alignment(x, y),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .42),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment(x, y),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(1, bounds.maxWidth - 40 * unit),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: startupCaptionBacking,
                      borderRadius: BorderRadius.circular(9 * unit),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: 6 * unit,
                        horizontal: 10 * unit,
                      ),
                      child: Text(
                        caption,
                        textAlign: x == 0
                            ? TextAlign.center
                            : (x < 0 ? TextAlign.left : TextAlign.right),
                        style: TextStyle(
                          inherit: false,
                          color: Colors.white,
                          fontFamily: framing.font.family,
                          fontWeight: FontWeight.w600,
                          fontSize: size * unit,
                          height: 1.16,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
