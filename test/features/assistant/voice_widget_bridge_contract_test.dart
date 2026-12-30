import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/voice_widget_bridge.dart';

void main() {
  test(
    'voice widget appearance accepts existing palettes and shared bounds',
    () {
      for (final name in ['light', 'dark', 'indigo', 'turquoise']) {
        final value = VoiceWidgetAppearance.fromMap({
          'theme': name,
          'transparency': .62,
        });
        expect(value.theme, name);
        expect(value.transparency, .62);
      }
      expect(
        VoiceWidgetAppearance.fromMap({
          'theme': 'invalid',
          'transparency': -2,
        }).theme,
        'dark',
      );
      expect(
        VoiceWidgetAppearance.fromMap({'transparency': -2}).transparency,
        0,
      );
      expect(
        VoiceWidgetAppearance.fromMap({'transparency': 2}).transparency,
        1,
      );
      expect(
        VoiceWidgetAppearance.fromMap({
          'transparency': double.nan,
        }).transparency,
        .62,
      );
      expect(VoiceWidgetAppearance.fromMap(null).theme, 'dark');
    },
  );
}
