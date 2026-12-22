import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

/// The upper end of the QDone create key has a long shoulder, while the
/// leading and lower edges turn more softly. These same proportions now
/// shape surfaces and controls in the three color palettes without changing
/// the monochrome QBiX geometry.
@immutable
class QDoneShape extends OutlinedBorder {
  const QDoneShape({
    this.radius = 18,
    this.cut = 20,
    this.angular = false,
    super.side,
  }) : assert(radius >= 0),
       assert(cut >= 0);

  final double radius;
  final double cut;
  final bool angular;

  static bool isAngular(BuildContext context) =>
      isAngularTheme(Theme.of(context));

  static bool isAngularTheme(ThemeData theme) =>
      QDoneAppearance.from(theme).interfaceStyle != InterfaceStyle.classic &&
      (theme.extension<QDoneThemeTokens>()?.id == QDoneThemeTokens.light.id ||
          (theme.extension<QDoneThemeTokens>() == null &&
              theme.brightness == Brightness.light));

  static OutlinedBorder of(
    BuildContext context, {
    double radius = 18,
    double cut = 20,
    BorderSide side = BorderSide.none,
  }) => context.isClassicQDone
      ? RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: side,
        )
      : QDoneShape(
          radius: radius,
          cut: cut,
          side: side,
          angular: isAngular(context),
        );

  static OutlinedBorder adapt(
    BuildContext context, {
    required OutlinedBorder monochrome,
    double radius = 18,
    double cut = 20,
  }) => context.isClassicQDone
      ? RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: monochrome.side,
        )
      : isAngular(context)
      ? monochrome
      : QDoneShape(radius: radius, cut: cut, side: monochrome.side);

  /// Keeps the child, padding, paint order, and animation unchanged. Use for
  /// existing filled surfaces that already express their colors in BoxDecoration.
  static Decoration surface(
    BuildContext context,
    BoxDecoration existing, {
    double radius = 18,
    double cut = 20,
  }) {
    if (context.isClassicQDone ||
        isAngular(context) ||
        existing.backgroundBlendMode != null) {
      return existing;
    }
    final border = existing.border;
    if (border != null && (border is! Border || !border.isUniform)) {
      return existing;
    }
    // BoxDecoration paints its shader with the fill's alpha, whereas
    // ShapeDecoration requires exactly one of color and gradient.
    final gradient = existing.gradient;
    final alpha = existing.color?.a ?? 1;
    return ShapeDecoration(
      color: gradient == null ? existing.color : null,
      gradient: alpha == 1 ? gradient : gradient?.scale(alpha),
      image: existing.image,
      shadows: existing.boxShadow,
      shape: QDoneShape(
        radius: radius,
        cut: cut,
        side: border is Border ? border.top : BorderSide.none,
      ),
    );
  }

  /// Matches the hero exactly when given its original 1.2dp inset and
  /// 17.0/20.0 radii. For small controls the shoulder shrinks with height.
  static Path path(
    Rect bounds, {
    double radius = 18,
    double cut = 20,
    bool angular = false,
    TextDirection? textDirection,
  }) {
    if (bounds.isEmpty) return Path();
    if (angular) {
      final r = math.min(radius * .2, bounds.shortestSide * .24);
      final c = math.min(cut, bounds.shortestSide * .42);
      return BeveledRectangleBorder(
        borderRadius: BorderRadiusDirectional.only(
          topStart: Radius.circular(r),
          topEnd: Radius.circular(c),
          bottomStart: Radius.circular(r),
          bottomEnd: Radius.circular(r),
        ),
      ).getOuterPath(bounds, textDirection: textDirection ?? TextDirection.ltr);
    }
    final r = math.min(radius, bounds.shortestSide * .46);
    final s = math.min(cut, math.min(bounds.width * .42, bounds.height * .44));
    final l = bounds.left, t = bounds.top, w = bounds.right, h = bounds.bottom;
    final tl = r * (16.8 / 17);
    final tail = Path()
      ..moveTo(l + tl, t)
      ..lineTo(w - s, t)
      ..quadraticBezierTo(w - s * .8, t, w - s * .65, t + s * .14)
      ..lineTo(w - s * .175, t + s * .61)
      ..quadraticBezierTo(w, t + s * .79, w, t + s * .99)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(l + tl, h)
      ..quadraticBezierTo(l, h, l, h - r)
      ..lineTo(l, t + tl)
      ..quadraticBezierTo(l, t, l + tl, t)
      ..close();
    if (textDirection == TextDirection.rtl) {
      return tail.transform(
        Float64List.fromList(<double>[
          -1,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          1,
          0,
          bounds.left + bounds.right,
          0,
          0,
          1,
        ]),
      );
    }
    return tail;
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => path(
    rect,
    radius: radius,
    cut: cut,
    angular: angular,
    textDirection: textDirection,
  );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => path(
    rect.deflate(side.strokeInset),
    radius: math.max(0, radius - side.strokeInset),
    cut: math.max(0, cut - side.strokeInset),
    angular: angular,
    textDirection: textDirection,
  );

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  QDoneShape copyWith({BorderSide? side}) => QDoneShape(
    radius: radius,
    cut: cut,
    angular: angular,
    side: side ?? this.side,
  );

  @override
  QDoneShape scale(double t) => QDoneShape(
    side: side.scale(t),
    radius: radius * t,
    cut: cut * t,
    angular: angular,
  );

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is QDoneShape && b.angular == angular) {
      return QDoneShape(
        side: BorderSide.lerp(side, b.side, t),
        radius: radius + (b.radius - radius) * t,
        cut: cut + (b.cut - cut) * t,
        angular: angular,
      );
    }
    return super.lerpTo(b, t);
  }

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is QDoneShape && a.angular == angular
      ? a.lerpTo(this, t)
      : super.lerpFrom(a, t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    if (side.width == 0) {
      canvas.drawPath(
        getOuterPath(rect, textDirection: textDirection),
        side.toPaint(),
      );
      return;
    }
    final outer = rect.inflate(side.strokeOutset);
    final inner = rect.deflate(side.strokeInset);
    final strokePath = getOuterPath(outer, textDirection: textDirection);
    if (!inner.isEmpty) {
      strokePath
        ..fillType = PathFillType.evenOdd
        ..addPath(
          getInnerPath(rect, textDirection: textDirection),
          Offset.zero,
        );
    }
    canvas.drawPath(strokePath, Paint()..color = side.color);
  }

  @override
  bool operator ==(Object other) =>
      other is QDoneShape &&
      side == other.side &&
      radius == other.radius &&
      cut == other.cut &&
      angular == other.angular;

  @override
  int get hashCode => Object.hash(side, radius, cut, angular);
}
