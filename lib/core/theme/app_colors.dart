import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';

class AppColors {
  const AppColors._();

  static const darkInk = Color(0xFF050812);
  static const darkVoid = darkInk;
  static const darkNavy = Color(0xFF080F20);
  static const darkPanelSolid = Color(0xFF10182B);
  static const darkPanel = Color(0xE610182B);
  static const deepBlue = Color(0xFF172747);
  static const electricBlue = Color(0xFF55C4EE);
  static const electricViolet = Color(0xFF6546D8);
  static const indigoViolet = Color(0xFF8874F1);
  static const magenta = Color(0xFFA078E8);
  static const darkText = Color(0xFFF3F6FC);
  static const darkMuted = Color(0xFFADB8D0);
  static const darkLine = Color(0xFF32446B);

  static const lightMist = Color(0xFFE6E5E1);
  static const lightIce = Color(0xFFE2E1DD);
  static const lightSky = Color(0xFFA5A29C);
  static const lightBlue = Color(0xFF242426);
  static const lightViolet = Color(0xFF414145);
  static const lightMagenta = Color(0xFF5C5B60);
  static const lightHighlight = Color(0xFFBFBEB9);
  static const lightText = Color(0xFF1B1B1D);
  static const lightMuted = Color(0xFF515151);
  static const lightLine = Color(0xFFA5A49F);
  static const lightSurface = Color(0xFFF4F3EF);
  static const lightElevatedSurface = Color(0xFFFCFBF8);
  static const lightSurfaceMuted = Color(0xFFDCDBD7);
  static const lightWarning = Color(0xFF994715);
  static const lightSuccess = Color(0xFF17664B);

  static const white = Color(0xFFFFFFFF);
  static const softWhite = Color(0xFFF2FBFF);
  static const violet = electricViolet;
  static const neonPurple = indigoViolet;
  static const cyan = electricBlue;
  static const turquoise = Color(0xFF8EDBFF);
  static const softBlueGreen = Color(0xFF9DEBFF);
  static const warning = Color(0xFFF4A261);
  static const success = Color(0xFF54D6A7);
  static const muted = darkMuted;

  static const liquidGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[electricViolet, indigoViolet, electricBlue, lightSky],
  );

  static const darkAuroraGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[darkInk, Color(0xFF091126), Color(0xFF101A31), deepBlue],
    stops: <double>[0, 0.38, 0.72, 1],
  );

  static const lightAuroraGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[lightMist, lightIce, Color(0xFFDAD9D6), Color(0xFFD4D3D0)],
    stops: <double>[0, 0.42, 0.78, 1],
  );

  static const lightLiquidGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[lightViolet, lightBlue, Color(0xFF3A393B)],
  );

  static Color surface(BuildContext context) {
    return tokens(context).surface;
  }

  static Color elevatedSurface(BuildContext context) {
    return tokens(context).elevatedSurface;
  }

  static Color mutedSurface(BuildContext context) {
    return tokens(context).mutedSurface;
  }

  static Color primaryFor(BuildContext context) {
    return tokens(context).primary;
  }

  static Color secondaryFor(BuildContext context) {
    return tokens(context).secondary;
  }

  static Color tertiaryFor(BuildContext context) {
    return tokens(context).tertiary;
  }

  static Color warningFor(BuildContext context) {
    return tokens(context).warning;
  }

  static Color successFor(BuildContext context) {
    return tokens(context).success;
  }

  static LinearGradient liquidGradientFor(BuildContext context) {
    return tokens(context).accentGradient;
  }

  static LinearGradient backgroundGradientFor(BuildContext context) {
    return tokens(context).backgroundGradient;
  }

  static List<Color> ribbonColorsFor(BuildContext context) {
    return tokens(context).ribbonColors;
  }

  static Color navBarFor(BuildContext context) {
    return tokens(context).navBar;
  }

  static Color navBorderFor(BuildContext context) {
    return tokens(context).navBorder;
  }

  static Color shadowFor(BuildContext context) {
    return tokens(context).shadow;
  }

  static Color accentForegroundFor(BuildContext context) {
    return tokens(context).accentForeground;
  }

  static Color line(BuildContext context) {
    return tokens(context).line;
  }

  static Color foreground(BuildContext context) {
    return tokens(context).foreground;
  }

  static Color subdued(BuildContext context) {
    return tokens(context).subdued;
  }

  static QDoneThemeTokens tokens(BuildContext context) {
    return Theme.of(context).extension<QDoneThemeTokens>() ??
        (Theme.of(context).brightness == Brightness.light
            ? QDoneThemeTokens.light
            : QDoneThemeTokens.graphite);
  }
}
