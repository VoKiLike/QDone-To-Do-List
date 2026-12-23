import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';

void main() {
  test(
    'legacy backup cannot reset the independently chosen design or background',
    () {
      const current = UserSettings(
        interfaceStyle: InterfaceStyle.classic,
        widgetColorStyle: WidgetColorStyle.turquoise,
        startupPage: StartupPage.calendar,
        ambientBackgroundStyle: AmbientBackgroundStyle.aurora,
      );
      final old = QDoneBackup.decode(
        '{"schemaVersion":3,"tasks":[],"settings":{"calendarShowCompleted":false}}',
      ).settingsFor(current);
      expect(old.startupPage, StartupPage.calendar);
      expect(old.interfaceStyle, InterfaceStyle.classic);
      expect(old.ambientBackgroundStyle, AmbientBackgroundStyle.aurora);
      expect(old.calendarShowCompleted, false);
      expect(old.widgetColorStyle, WidgetColorStyle.turquoise);
      final roundTrip = QDoneBackup.decode(
        QDoneBackup.encode(tasks: [], settings: current),
      ).settingsFor(const UserSettings());
      expect(roundTrip.startupPage, StartupPage.calendar);
      expect(roundTrip.interfaceStyle, InterfaceStyle.classic);
      expect(roundTrip.widgetColorStyle, WidgetColorStyle.turquoise);
      expect(roundTrip.ambientBackgroundStyle, AmbientBackgroundStyle.aurora);
      final corrupt = UserSettings.fromJson({
        'interfaceStyle': 17,
        'ambientBackgroundStyle': 'not-a-style',
      });
      expect(corrupt.interfaceStyle, InterfaceStyle.modern);
      expect(corrupt.ambientBackgroundStyle, AmbientBackgroundStyle.grid);
    },
  );
  test(
    'classic uses the original light palette; all scheme/background pairs are stable',
    () {
      for (final make in [
        AppTheme.light,
        AppTheme.dark,
        AppTheme.indigo,
        AppTheme.turquoise,
      ]) {
        for (final style in InterfaceStyle.values) {
          for (final background in AmbientBackgroundStyle.values) {
            final t = make(style, background);
            expect(identical(t, make(style, background)), isTrue);
            expect(QDoneAppearance.from(t).interfaceStyle, style);
            expect(QDoneAppearance.from(t).ambientBackgroundStyle, background);
          }
        }
      }
      expect(
        AppTheme.light(
          InterfaceStyle.classic,
        ).extension<QDoneThemeTokens>()!.primary,
        QDoneThemeTokens.classicLight.primary,
      );
      expect(
        AppTheme.light().extension<QDoneThemeTokens>()!.primary,
        isNot(QDoneThemeTokens.classicLight.primary),
      );
    },
  );
}
