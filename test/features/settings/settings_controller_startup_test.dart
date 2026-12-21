import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/features/settings/data/startup_background_repository.dart';
import 'package:qdone/features/settings/domain/settings_repository.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';

void main() {
  test('cancelled picker leaves startup settings unchanged', () async {
    final settingsRepository = _FakeSettingsRepository();
    final backgroundRepository = _FakeStartupBackgroundRepository();
    final controller = SettingsController(
      settingsRepository,
      backgroundRepository,
    );
    await controller.load();

    final selected = await controller.addStartupBackground();

    expect(selected, isFalse);
    expect(_settingsOf(controller).startupBackgroundPaths, isEmpty);
    expect(settingsRepository.saveCount, 0);
  });

  test(
    'selected photo becomes active and standard reset keeps it reusable',
    () async {
      final settingsRepository = _FakeSettingsRepository();
      final backgroundRepository = _FakeStartupBackgroundRepository()
        ..nextPickedPath = '/stored/startup.jpg';
      final controller = SettingsController(
        settingsRepository,
        backgroundRepository,
      );
      await controller.load();

      final selected = await controller.addStartupBackground();

      expect(selected, isTrue);
      expect(
        _settingsOf(controller).selectedStartupBackgroundPath,
        '/stored/startup.jpg',
      );
      expect(_settingsOf(controller).startupUseCustomBackground, isTrue);

      await controller.resetStartupBackground();

      expect(_settingsOf(controller).startupUseCustomBackground, isFalse);
      expect(_settingsOf(controller).selectedStartupBackgroundPath, isNull);
      expect(_settingsOf(controller).startupBackgroundPaths, <String>[
        '/stored/startup.jpg',
      ]);

      await controller.selectStartupBackground('/stored/startup.jpg');

      expect(_settingsOf(controller).startupUseCustomBackground, isTrue);
      expect(
        _settingsOf(controller).selectedStartupBackgroundPath,
        '/stored/startup.jpg',
      );
    },
  );
}

UserSettings _settingsOf(SettingsController controller) =>
    controller.state.asData!.value;

class _FakeSettingsRepository implements SettingsRepository {
  UserSettings settings = const UserSettings();
  int saveCount = 0;

  @override
  Future<UserSettings> read() async => settings;

  @override
  Future<void> reloadExternal() async {}

  @override
  Future<void> save(UserSettings settings) async {
    this.settings = settings;
    saveCount += 1;
  }
}

class _FakeStartupBackgroundRepository extends StartupBackgroundRepository {
  String? nextPickedPath;

  @override
  Future<String?> pickAndStoreBackground() async => nextPickedPath;
}
