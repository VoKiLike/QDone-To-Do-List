import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:qdone/features/settings/data/startup_background_repository.dart';
import 'package:qdone/features/settings/domain/settings_repository.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/startup/domain/startup_composition.dart';
import 'package:qdone/features/startup/presentation/startup_editor.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';

void main() {
  test('crop preserves the touch point and respects an edge at max zoom', () {
    const base = StartupComposition();
    final dragged = cropAfterGesture(
      start: base,
      view: const Size(100, 200),
      source: const Size(300, 200),
      origin: const Offset(50, 100),
      now: const Offset(75, 100),
      scale: 1,
    );
    expect(dragged.x, .375);
    final zoom = cropAfterGesture(
      start: base,
      view: const Size(100, 200),
      source: const Size(300, 200),
      origin: const Offset(25, 75),
      now: const Offset(25, 75),
      scale: 2,
    );
    expect(zoom.zoom, 2);
    expect(zoom.x, .45);
    expect(zoom.y, .375);
    final end = cropAfterGesture(
      start: zoom,
      view: const Size(100, 200),
      source: const Size(300, 200),
      origin: Offset.zero,
      now: const Offset(10000, -10000),
      scale: 4,
    );
    expect((end.x, end.y, end.zoom), (0, 1, 3));
  });
  test(
    'legacy defaults to center and edits are bounded, per photo, private on transfer',
    () {
      final previous = UserSettings.fromJson({
        'startupBackgroundPaths': ['a', 'b'],
        'startupUseCustomBackground': true,
      });
      expect(previous.framingFor('a').phrase, '');
      expect(previous.framingFor('a').zoom, 1);
      final present = previous.copyWith(
        startupCompositions: {
          'a': const StartupComposition(
            x: .3,
            zoom: 1.5,
            phrase: 'Идём!',
            font: StartupFont.caveat,
            position: StartupPosition.bottomLeft,
          ),
        },
      );
      final read = UserSettings.fromJson(
        jsonDecode(jsonEncode(present.toJson())) as Map<String, dynamic>,
      );
      expect(read.framingFor('a').toJson(), present.framingFor('a').toJson());
      expect(read.framingFor('b').phrase, '');
      final invalid = StartupComposition.fromJson({
        'x': double.nan,
        'y': -3,
        'zoom': 22,
        'font': 'bogus',
        'phrase': 'д' * 150,
      });
      expect(
        (
          invalid.x,
          invalid.y,
          invalid.zoom,
          invalid.font,
          invalid.phrase.length,
        ),
        (.5, 0, 3, StartupFont.onest, 96),
      );
      final exported = QDoneBackup.encode(tasks: [], settings: present);
      expect(exported, isNot(contains('Идём!')));
      final merged = QDoneBackup.decode(exported).settingsFor(present);
      expect(merged.framingFor('a').phrase, 'Идём!');
    },
  );
  test(
    'cancel deletes only the new working copy; lost picker result does not replace the live photo',
    () async {
      final prefs = _Prefs(
        const UserSettings(
          startupBackgroundPaths: ['old'],
          selectedStartupBackgroundPath: 'old',
          startupUseCustomBackground: true,
        ),
      );
      final photos = _Gallery();
      final controller = SettingsController(prefs, photos);
      addTearDown(controller.dispose);
      await controller.load();
      final result = await controller.addStartupBackground(
        edit: (path) async => null,
      );
      expect(result, false);
      expect(photos.deleted, ['new-copy']);
      expect(prefs.value.selectedStartupBackgroundPath, 'old');
      await controller.recoverLostStartupBackground();
      expect(prefs.value.startupBackgroundPaths, ['recovered-copy', 'old']);
      expect(prefs.value.selectedStartupBackgroundPath, 'old');
    },
  );
  testWidgets(
    'rendered crop really moves independent source pixels at launch',
    (t) async {
      final photo = _Photo(), key = GlobalKey();
      Future<void> display(double x) async {
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 90,
                  height: 180,
                  child: StartupArtwork(
                    photo: photo,
                    composition: StartupComposition(x: x, zoom: 1.5),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump();
      }

      await display(0);
      photo.show();
      await t.pumpAndSettle();
      Future<List<int>?> pixel() => t.runAsync(() async {
        final layer =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await layer.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final i = (image.width * 90 + 45) * 4;
          return [data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)];
        } finally {
          image.dispose();
        }
      });
      expect(await pixel(), [255, 0, 0]);
      await display(1);
      expect(await pixel(), [0, 0, 255]);
    },
  );
  testWidgets(
    'a real editor changes crop, adds a Cyrillic handwriting caption and returns only on Save',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      StartupComposition? saved;
      final photo = _Photo();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saved = await Navigator.push<StartupComposition>(
                    c,
                    MaterialPageRoute(
                      builder: (_) => StartupPhotoEditor(photo: photo),
                    ),
                  );
                },
                child: const Text('Выбрать'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Выбрать'));
      await t.pumpAndSettle();
      expect(find.text('Ваша надпись'), findsNothing);
      photo.show();
      await t.pumpAndSettle();
      final at = t.getCenter(find.byKey(const Key('startup-editor-frame')));
      final p1 = await t.startGesture(at);
      await p1.moveBy(const Offset(-8, 0));
      await t.pump();
      await p1.moveBy(const Offset(-26, 0));
      await t.pump();
      expect(
        t.widget<StartupArtwork>(find.byType(StartupArtwork)).composition.x,
        greaterThan(.5),
      );
      final p2 = await t.startGesture(at + const Offset(24, 0));
      await p1.moveBy(const Offset(-18, 0));
      await p2.moveBy(const Offset(18, 0));
      await t.pump();
      expect(
        t.widget<StartupArtwork>(find.byType(StartupArtwork)).composition.zoom,
        greaterThan(1.3),
      );
      await p2.up();
      await p1.up();
      await t.pump();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.text('Добавить мотивационную надпись'));
      await t.enterText(find.byType(TextField), 'Дыши. Всё получится.');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await tap(find.text('Caveat'));
      await tap(find.byKey(const ValueKey('startup-anchor-bottomRight')));
      expect(saved, isNull);
      final art = t.widget<StartupArtwork>(find.byType(StartupArtwork));
      expect(art.composition.font, StartupFont.caveat);
      expect(art.composition.x, greaterThan(.5));
      await tap(find.byKey(const Key('startup-editor-save')));
      expect(saved!.phrase, 'Дыши. Всё получится.');
      expect(saved!.position, StartupPosition.bottomRight);
      expect(t.takeException(), isNull);
    },
  );
}

class _Photo extends ImageProvider<_Photo> {
  final loaded = Completer<ImageInfo>();
  @override
  Future<_Photo> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_Photo key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(loaded.future);
  void show() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const Color(0xffff0000), ui.BlendMode.src);
    canvas.drawRect(
      const Rect.fromLTWH(160, 0, 160, 180),
      Paint()..color = const Color(0xff0000ff),
    );
    final pic = recorder.endRecording();
    final img = pic.toImageSync(320, 180);
    pic.dispose();
    loaded.complete(ImageInfo(image: img));
  }
}

class _Gallery extends Fake implements StartupBackgroundRepository {
  final deleted = <String>[];
  @override
  Future<String?> pickAndStoreBackground() async => 'new-copy';
  @override
  Future<String?> recoverLostBackground() async => 'recovered-copy';
  @override
  Future<void> deleteBackground(String path) async => deleted.add(path);
}

class _Prefs implements SettingsRepository {
  _Prefs(this.value);
  UserSettings value;
  @override
  Future<UserSettings> read() async => value;
  @override
  Future<void> save(UserSettings settings) async {
    value = settings;
  }

  @override
  Future<void> reloadExternal() async {}
}
