import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

/// Available to widgets in the shell, nested navigators and modal routes alike.
@immutable
class QDoneAppearance extends ThemeExtension<QDoneAppearance> {
  const QDoneAppearance({
    this.interfaceStyle = InterfaceStyle.modern,
    this.ambientBackgroundStyle = AmbientBackgroundStyle.grid,
  });
  final InterfaceStyle interfaceStyle;
  final AmbientBackgroundStyle ambientBackgroundStyle;

  static QDoneAppearance from(ThemeData theme) =>
      theme.extension<QDoneAppearance>() ?? const QDoneAppearance();

  static SystemUiOverlayStyle systemBarsFor(Brightness brightness) {
    final icons = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: brightness,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: true,
    );
  }

  @override
  QDoneAppearance copyWith({
    InterfaceStyle? interfaceStyle,
    AmbientBackgroundStyle? ambientBackgroundStyle,
  }) => QDoneAppearance(
    interfaceStyle: interfaceStyle ?? this.interfaceStyle,
    ambientBackgroundStyle:
        ambientBackgroundStyle ?? this.ambientBackgroundStyle,
  );

  @override
  QDoneAppearance lerp(covariant QDoneAppearance? other, double t) =>
      other == null || t < .5 ? this : other;
}

extension QDoneAppearanceContext on BuildContext {
  bool get isClassicQDone =>
      QDoneAppearance.from(Theme.of(this)).interfaceStyle ==
      InterfaceStyle.classic;
  AmbientBackgroundStyle get qdoneAmbientBackground =>
      QDoneAppearance.from(Theme.of(this)).ambientBackgroundStyle;
}
