import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/app_fonts.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';

void main() {
  test('theme factories expose the expected palette extension', () {
    expect(
      AppTheme.light().extension<QDoneThemeTokens>()?.id,
      QDoneThemeTokens.light.id,
    );
    expect(
      AppTheme.dark().extension<QDoneThemeTokens>()?.id,
      QDoneThemeTokens.graphite.id,
    );
    expect(
      AppTheme.indigo().extension<QDoneThemeTokens>()?.id,
      QDoneThemeTokens.indigo.id,
    );
    expect(
      AppTheme.turquoise().extension<QDoneThemeTokens>()?.id,
      QDoneThemeTokens.turquoise.id,
    );
  });
  test(
    'choice chips use only palette tokens and QBiX is genuinely monochrome',
    () {
      for (final make in [
        AppTheme.light,
        AppTheme.dark,
        AppTheme.indigo,
        AppTheme.turquoise,
      ]) {
        for (final style in InterfaceStyle.values) {
          final theme = make(style);
          final tokens = theme.extension<QDoneThemeTokens>()!;
          expect(theme.chipTheme.backgroundColor, tokens.surface);
          expect(theme.chipTheme.selectedColor, tokens.mutedSurface);
          expect(theme.chipTheme.labelStyle?.color, tokens.foreground);
          expect(theme.chipTheme.labelStyle?.fontFamily, AppFonts.text);
          expect(theme.chipTheme.checkmarkColor, tokens.primary);
        }
      }
      expect((AppTheme.light().chipTheme.shape as QDoneShape).angular, isTrue);
    },
  );
}
