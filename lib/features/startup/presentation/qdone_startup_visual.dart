import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';

class QDoneStartupVisual extends StatelessWidget {
  const QDoneStartupVisual({
    super.key,
    this.customBackgroundPath,
    this.contentOpacity,
    this.contentScale,
    this.backgroundScale,
    this.isPreview = false,
  });

  final String? customBackgroundPath;
  final Animation<double>? contentOpacity;
  final Animation<double>? contentScale;
  final Animation<double>? backgroundScale;
  final bool isPreview;

  @override
  Widget build(BuildContext context) {
    final path = customBackgroundPath;
    final hasCustomBackground =
        path != null && path.isNotEmpty && File(path).existsSync();
    return hasCustomBackground
        ? _CustomPhotoStartup(
            path: path,
            contentOpacity: contentOpacity,
            backgroundScale: backgroundScale,
            isPreview: isPreview,
          )
        : _StandardStartup(
            contentOpacity: contentOpacity,
            contentScale: contentScale,
            isPreview: isPreview,
          );
  }
}

class _StandardStartup extends StatelessWidget {
  const _StandardStartup({
    required this.contentOpacity,
    required this.contentScale,
    required this.isPreview,
  });

  final Animation<double>? contentOpacity;
  final Animation<double>? contentScale;
  final bool isPreview;

  @override
  Widget build(BuildContext context) {
    final tokens =
        Theme.of(context).extension<QDoneThemeTokens>() ??
        QDoneThemeTokens.graphite;
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                tokens.primary.withValues(alpha: tokens.isLight ? 0.10 : 0.14),
                tokens.secondary.withValues(alpha: 0),
              ],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(isPreview ? 6 : 12),
            child: Image.asset(
              tokens.isLight
                  ? 'assets/images/qdone_startup_logo_black.png'
                  : 'assets/images/qdone_startup_logo_white.png',
              key: const Key('qdone-startup-standard-logo'),
              width: isPreview ? 120 : 300,
              height: isPreview ? 120 : 300,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
        SizedBox(height: isPreview ? 10 : 18),
        QDoneBrandText(
          fontSize: isPreview ? 24 : 32,
          color: tokens.foreground,
          letterSpacing: isPreview ? 5.0 : 8.0,
        ),
      ],
    );
    content = _AnimatedStartupContent(
      opacity: contentOpacity,
      scale: contentScale,
      child: FittedBox(fit: BoxFit.scaleDown, child: content),
    );
    return LiquidBackground(
      child: SafeArea(child: Center(child: content)),
    );
  }
}

class _CustomPhotoStartup extends StatelessWidget {
  const _CustomPhotoStartup({
    required this.path,
    required this.contentOpacity,
    required this.backgroundScale,
    required this.isPreview,
  });

  final String path;
  final Animation<double>? contentOpacity;
  final Animation<double>? backgroundScale;
  final bool isPreview;

  @override
  Widget build(BuildContext context) {
    final tokens =
        Theme.of(context).extension<QDoneThemeTokens>() ??
        QDoneThemeTokens.graphite;
    final media = MediaQuery.of(context);
    final cacheWidth = isPreview
        ? (media.size.width * media.devicePixelRatio).clamp(540, 1080).round()
        : (media.size.width * media.devicePixelRatio).clamp(720, 1600).round();
    final reduceMotion = media.disableAnimations;
    final effectiveScale = reduceMotion ? null : backgroundScale;

    Widget image = Image.file(
      File(path),
      key: const Key('qdone-startup-custom-image'),
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(color: tokens.canvas),
    );
    if (effectiveScale != null) {
      image = ScaleTransition(scale: effectiveScale, child: image);
    }

    Widget brand = QDoneBrandText(
      key: const Key('qdone-startup-custom-brand'),
      fontSize: isPreview
          ? 25
          : (media.size.width * 0.145).clamp(48, 64).toDouble(),
      color: Colors.white,
      letterSpacing: isPreview ? 4.6 : 7.2,
      fontWeight: FontWeight.w700,
    );
    if (contentOpacity != null) {
      brand = FadeTransition(opacity: contentOpacity!, child: brand);
    }

    return ColoredBox(
      color: tokens.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ClipRect(child: image),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Colors.black.withValues(alpha: 0.52),
                  Colors.black.withValues(alpha: 0.08),
                  tokens.canvas.withValues(alpha: 0.58),
                ],
                stops: const <double>[0, 0.46, 1],
              ),
            ),
          ),
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                isPreview ? 14 : 28,
                isPreview ? 12 : media.padding.top + 28,
                isPreview ? 14 : 28,
                isPreview ? 14 : 28,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.34),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: isPreview ? 5 : 0),
                  child: brand,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedStartupContent extends StatelessWidget {
  const _AnimatedStartupContent({
    required this.opacity,
    required this.scale,
    required this.child,
  });

  final Animation<double>? opacity;
  final Animation<double>? scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget result = child;
    if (scale != null && !MediaQuery.disableAnimationsOf(context)) {
      result = ScaleTransition(scale: scale!, child: result);
    }
    if (opacity != null) {
      result = FadeTransition(opacity: opacity!, child: result);
    }
    return result;
  }
}
