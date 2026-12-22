import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_fonts.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/theme/qdone_shape.dart';

class AppTheme {
  const AppTheme._();

  // At most four palettes × two interfaces × three backgrounds. A task change
  // never allocates a new ThemeData or invalidates Navigator/page state.
  static final _themes =
      <(QDoneThemeTokens, InterfaceStyle, AmbientBackgroundStyle), ThemeData>{};

  static ThemeData light([
    InterfaceStyle style = InterfaceStyle.modern,
    AmbientBackgroundStyle background = AmbientBackgroundStyle.grid,
  ]) => _for(
    style == InterfaceStyle.classic
        ? QDoneThemeTokens.classicLight
        : QDoneThemeTokens.light,
    style,
    background,
  );
  static ThemeData dark([
    InterfaceStyle style = InterfaceStyle.modern,
    AmbientBackgroundStyle background = AmbientBackgroundStyle.grid,
  ]) => _for(QDoneThemeTokens.graphite, style, background);
  static ThemeData indigo([
    InterfaceStyle style = InterfaceStyle.modern,
    AmbientBackgroundStyle background = AmbientBackgroundStyle.grid,
  ]) => _for(QDoneThemeTokens.indigo, style, background);
  static ThemeData turquoise([
    InterfaceStyle style = InterfaceStyle.modern,
    AmbientBackgroundStyle background = AmbientBackgroundStyle.grid,
  ]) => _for(QDoneThemeTokens.turquoise, style, background);

  static ThemeData _for(
    QDoneThemeTokens tokens,
    InterfaceStyle style,
    AmbientBackgroundStyle background,
  ) => _themes.putIfAbsent(
    (tokens, style, background),
    () => _build(
      tokens,
      QDoneAppearance(
        interfaceStyle: style,
        ambientBackgroundStyle: background,
      ),
    ),
  );

  static ThemeData _build(QDoneThemeTokens tokens, QDoneAppearance appearance) {
    final classic = appearance.interfaceStyle == InterfaceStyle.classic;
    final brightness = tokens.isLight ? Brightness.light : Brightness.dark;
    final base = ThemeData(brightness: brightness, useMaterial3: true);
    final colorScheme = tokens.isLight
        ? ColorScheme.light(
            primary: tokens.primary,
            onPrimary: tokens.accentForeground,
            primaryContainer: tokens.mutedSurface,
            onPrimaryContainer: tokens.foreground,
            secondary: tokens.secondary,
            onSecondary: tokens.accentForeground,
            secondaryContainer: tokens.surface,
            onSecondaryContainer: tokens.foreground,
            tertiary: tokens.tertiary,
            onTertiary: tokens.accentForeground,
            surface: tokens.surface,
            onSurface: tokens.foreground,
            onSurfaceVariant: tokens.subdued,
            error: tokens.warning,
            onError: tokens.accentForeground,
            outline: tokens.line,
            outlineVariant: tokens.mutedSurface,
            shadow: tokens.shadow,
          )
        : ColorScheme.dark(
            primary: tokens.primary,
            onPrimary: tokens.canvas,
            primaryContainer: tokens.mutedSurface,
            onPrimaryContainer: tokens.foreground,
            secondary: tokens.secondary,
            onSecondary: tokens.canvas,
            secondaryContainer: tokens.mutedSurface,
            onSecondaryContainer: tokens.foreground,
            tertiary: tokens.tertiary,
            onTertiary: tokens.canvas,
            surface: tokens.surface,
            onSurface: tokens.foreground,
            onSurfaceVariant: tokens.subdued,
            error: tokens.warning,
            onError: tokens.canvas,
            outline: tokens.line,
            outlineVariant: tokens.mutedSurface,
            shadow: tokens.shadow,
          );

    return base.copyWith(
      scaffoldBackgroundColor: tokens.canvas,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: tokens.primary.withValues(alpha: .16),
      hoverColor: tokens.primary.withValues(alpha: .09),
      focusColor: tokens.primary.withValues(alpha: .15),
      colorScheme: colorScheme,
      extensions: <ThemeExtension<dynamic>>[tokens, appearance],
      textTheme: _textTheme(base.textTheme, tokens.foreground),
      appBarTheme: AppBarTheme(
        systemOverlayStyle: QDoneAppearance.systemBarsFor(brightness),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(
        color: tokens.line.withValues(alpha: tokens.isLight ? 0.62 : 0.72),
        thickness: 1,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
      ),
      chipTheme: base.chipTheme.copyWith(
        // Do not leak the unthemed Material 3 lavender surface into QBiX.
        backgroundColor: tokens.surface,
        selectedColor: tokens.mutedSurface,
        disabledColor: tokens.mutedSurface.withValues(alpha: .55),
        labelStyle: TextStyle(
          color: tokens.foreground,
          fontFamily: AppFonts.text,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
        secondaryLabelStyle: TextStyle(
          color: tokens.foreground,
          fontFamily: AppFonts.text,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
        checkmarkColor: tokens.primary,
        side: BorderSide(color: tokens.line),
        shape: classic
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))
            : QDoneShape(radius: 13, cut: 15, angular: tokens.isLight),
      ),
      timePickerTheme: classic || tokens.isLight
          ? base.timePickerTheme
          : const TimePickerThemeData(
              shape: QDoneShape(radius: 23, cut: 30),
              hourMinuteShape: QDoneShape(radius: 16, cut: 20),
              dayPeriodShape: QDoneShape(radius: 12, cut: 14),
            ),
      popupMenuTheme: classic || tokens.isLight
          ? base.popupMenuTheme
          : const PopupMenuThemeData(shape: QDoneShape(radius: 18, cut: 21)),
      dialogTheme: _dialogTheme(tokens, classic),
      datePickerTheme: _datePickerTheme(tokens, classic),
      inputDecorationTheme: _inputDecorationTheme(tokens, classic),
      snackBarTheme: _snackBarTheme(tokens, classic),
      textButtonTheme: TextButtonThemeData(
        style: _tapReleaseButtonStyle(
          tokens,
          classic,
          foregroundColor: tokens.primary,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: _tapReleaseButtonStyle(
          tokens,
          classic,
          foregroundColor: tokens.accentForeground,
          backgroundColor: tokens.primary,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _tapReleaseButtonStyle(
          tokens,
          classic,
          foregroundColor: tokens.foreground,
          backgroundColor: tokens.elevatedSurface,
          side: BorderSide(color: tokens.line, width: 1.2),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _tapReleaseButtonStyle(
          tokens,
          classic,
          foregroundColor: tokens.foreground,
          side: BorderSide(color: tokens.primary, width: 1.2),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: _tapReleaseButtonStyle(
          tokens,
          classic,
          foregroundColor: tokens.foreground,
        ),
      ),
    );
  }

  static ButtonStyle _tapReleaseButtonStyle(
    QDoneThemeTokens tokens,
    bool classic, {
    Color? foregroundColor,
    Color? backgroundColor,
    BorderSide? side,
    double? elevation,
  }) {
    return ButtonStyle(
      splashFactory: NoSplash.splashFactory,
      shape: classic
          ? WidgetStatePropertyAll<OutlinedBorder>(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            )
          : tokens.isLight
          ? null
          : const WidgetStatePropertyAll<OutlinedBorder>(
              QDoneShape(radius: 16, cut: 19),
            ),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        final ink = foregroundColor ?? tokens.primary;
        if (states.contains(WidgetState.pressed)) {
          return ink.withValues(alpha: .18);
        }
        if (states.contains(WidgetState.focused)) {
          return ink.withValues(alpha: .15);
        }
        if (states.contains(WidgetState.hovered)) {
          return ink.withValues(alpha: .09);
        }
        return null;
      }),
      foregroundColor: foregroundColor == null
          ? null
          : WidgetStatePropertyAll(foregroundColor),
      backgroundColor: backgroundColor == null
          ? null
          : WidgetStatePropertyAll(backgroundColor),
      side: side == null ? null : WidgetStatePropertyAll(side),
      elevation: elevation == null ? null : WidgetStatePropertyAll(elevation),
    );
  }

  static TextTheme _textTheme(TextTheme base, Color color) {
    return base
        .apply(bodyColor: color, displayColor: color, fontFamily: AppFonts.text)
        .copyWith(
          headlineSmall: base.headlineSmall?.copyWith(
            fontFamily: AppFonts.text,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          headlineMedium: base.headlineMedium?.copyWith(
            fontFamily: AppFonts.text,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontFamily: AppFonts.text,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          titleMedium: base.titleMedium?.copyWith(
            fontFamily: AppFonts.text,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          labelLarge: base.labelLarge?.copyWith(
            fontFamily: AppFonts.text,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          bodyMedium: base.bodyMedium?.copyWith(
            fontFamily: AppFonts.text,
            height: 1.42,
            letterSpacing: 0,
          ),
          bodySmall: base.bodySmall?.copyWith(
            fontFamily: AppFonts.text,
            height: 1.35,
            letterSpacing: 0,
          ),
        );
  }

  static InputDecorationTheme _inputDecorationTheme(
    QDoneThemeTokens tokens,
    bool classic,
  ) {
    // Keep OutlineInputBorder's floating label gap. Its asymmetrical radii
    // echo the flowing silhouette while preserving Material's notch behavior.
    final corner = classic || tokens.isLight
        ? BorderRadius.circular(18)
        : const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(29),
            bottomRight: Radius.circular(14),
            bottomLeft: Radius.circular(18),
          );
    return InputDecorationTheme(
      filled: true,
      fillColor: tokens.elevatedSurface,
      labelStyle: TextStyle(color: tokens.subdued),
      hintStyle: TextStyle(color: tokens.subdued.withValues(alpha: 0.86)),
      border: OutlineInputBorder(
        borderRadius: corner,
        borderSide: BorderSide(
          color: tokens.line,
          width: tokens.isLight ? 1.2 : 1,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: corner,
        borderSide: BorderSide(
          color: tokens.line,
          width: tokens.isLight ? 1.2 : 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: corner,
        borderSide: BorderSide(color: tokens.primary, width: 1.6),
      ),
    );
  }

  static DialogThemeData _dialogTheme(QDoneThemeTokens tokens, bool classic) {
    return DialogThemeData(
      backgroundColor: tokens.elevatedSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      shape: classic || tokens.isLight
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))
          : const QDoneShape(radius: 25, cut: 31),
    );
  }

  static DatePickerThemeData _datePickerTheme(
    QDoneThemeTokens tokens,
    bool classic,
  ) {
    return DatePickerThemeData(
      backgroundColor: tokens.elevatedSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      shadowColor: tokens.shadow.withValues(
        alpha: tokens.isLight ? 0.14 : 0.46,
      ),
      shape: classic || tokens.isLight
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))
          : const QDoneShape(radius: 25, cut: 31),
      headerBackgroundColor: tokens.mutedSurface,
      headerForegroundColor: tokens.foreground,
      weekdayStyle: TextStyle(
        color: tokens.subdued,
        fontWeight: FontWeight.w700,
      ),
      dayForegroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return tokens.accentForeground;
        }
        if (states.contains(WidgetState.disabled)) {
          return tokens.subdued.withValues(alpha: 0.42);
        }
        return tokens.foreground;
      }),
      dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return tokens.primary;
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return tokens.primary.withValues(alpha: tokens.isLight ? 0.14 : 0.22);
        }
        return Colors.transparent;
      }),
      todayForegroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return tokens.accentForeground;
        }
        return tokens.primary;
      }),
      todayBorder: BorderSide(color: tokens.primary, width: 1.4),
      yearForegroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return tokens.accentForeground;
        }
        if (states.contains(WidgetState.disabled)) {
          return tokens.subdued.withValues(alpha: 0.42);
        }
        return tokens.foreground;
      }),
      yearBackgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return tokens.primary;
        }
        return Colors.transparent;
      }),
      cancelButtonStyle: TextButton.styleFrom(
        foregroundColor: tokens.secondary,
      ),
      confirmButtonStyle: TextButton.styleFrom(
        foregroundColor: tokens.secondary,
      ),
    );
  }

  static SnackBarThemeData _snackBarTheme(
    QDoneThemeTokens tokens,
    bool classic,
  ) {
    return SnackBarThemeData(
      backgroundColor: tokens.isLight
          ? tokens.foreground
          : tokens.elevatedSurface,
      contentTextStyle: TextStyle(
        color: tokens.isLight ? Colors.white : tokens.foreground,
        fontFamily: AppFonts.text,
        fontWeight: FontWeight.w700,
      ),
      behavior: SnackBarBehavior.floating,
      shape: classic || tokens.isLight
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))
          : const QDoneShape(radius: 16, cut: 19),
    );
  }
}
