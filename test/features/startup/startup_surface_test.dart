import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/features/startup/presentation/qdone_startup_gate.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';

void main() {
  Widget mount({
    bool ready = true,
    ImageProvider? image,
    bool reduced = false,
    ThemeData? theme,
    required VoidCallback released,
    Widget? child,
  }) => MaterialApp(
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: QDoneStartupSurface(
        ready: ready,
        photo: image,
        onReleased: released,
        child: child ?? const Text('Задачи'),
      ),
    ),
  );

  testWidgets(
    'ready standard start is immediately interactive; home is not remounted',
    (tester) async {
      var initializations = 0;
      var releases = 0;
      await tester.pumpWidget(
        mount(
          released: () => releases++,
          child: _CounterMount(() => initializations++),
        ),
      );
      expect(releases, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.byType(StartupArtwork), findsNothing);
      expect(initializations, 1);
      expect(releases, 1);
    },
  );
  testWidgets('reduced motion removes the brand overlay immediately', (
    tester,
  ) async {
    await tester.pumpWidget(mount(reduced: true, released: () {}));
    await tester.pump();
    expect(find.byType(StartupArtwork), findsNothing);
  });
  testWidgets('stalled preferences or tasks cannot leave an infinite splash', (
    tester,
  ) async {
    var releases = 0;
    await tester.pumpWidget(mount(ready: false, released: () => releases++));
    await tester.pump(const Duration(milliseconds: 6999));
    expect(releases, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(releases, 1);
  });
  testWidgets('personal photo has four seconds from its first actual frame', (
    tester,
  ) async {
    final photo = _ControlledPhoto();
    var releases = 0;
    await tester.pumpWidget(mount(image: photo, released: () => releases++));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Пропустить'), findsNothing);
    photo.show();
    // Deliver image stream, paint decoded frame, then materialize the skip control.
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(find.text('Пропустить'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3999));
    expect(releases, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(releases, 1);
  });
  testWidgets(
    'custom photo keeps home mounted without ambient ticks until skip',
    (tester) async {
      final photo = _ControlledPhoto();
      late ValueNotifier<double> clock;
      var releases = 0;
      await tester.pumpWidget(
        mount(
          image: photo,
          released: () => releases++,
          child: AmbientLayer(
            builder: (_, phase) {
              clock = phase;
              return const Text('Задачи');
            },
          ),
        ),
      );
      final initial = clock;
      photo.show();
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      final skip = find.text('Пропустить');
      expect(skip, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 900));
      expect(releases, 0);
      expect(clock.value, 0, reason: 'No ambient repaints behind the photo');
      await tester.tap(skip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      expect(releases, 1);
      expect(clock, same(initial), reason: 'Do not remount home on release');
      expect(clock.value, greaterThan(0));
    },
  );
  for (final (label, theme) in [
    ('modern/indigo', AppTheme.indigo()),
    ('classic/light', AppTheme.light(InterfaceStyle.classic)),
  ]) {
    testWidgets(
      'skip is a compact photo caption with a full tap target: $label',
      (tester) async {
        final photo = _ControlledPhoto();
        var releases = 0;
        await tester.pumpWidget(
          mount(image: photo, theme: theme, released: () => releases++),
        );
        photo.show();
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
        final target = find.byKey(const ValueKey('startup-skip-target'));
        final caption = find.byKey(const ValueKey('startup-skip-caption'));
        final hit = tester.getRect(target);
        final painted = tester.getRect(caption);
        expect(hit.height, greaterThanOrEqualTo(48));
        expect(hit.width, greaterThanOrEqualTo(48));
        expect(painted.height, lessThan(hit.height));
        final decoration =
            tester.widget<AnimatedContainer>(caption).decoration!
                as BoxDecoration;
        expect(decoration.border, isNull);
        expect(decoration.color, startupCaptionBacking);
        expect(
          find.descendant(of: target, matching: find.byType(Icon)),
          findsNothing,
        );
        final outsideCaption = Offset(hit.center.dx, hit.top + 2);
        expect(painted.contains(outsideCaption), isFalse);
        await tester.tapAt(outsideCaption);
        expect(releases, 1);
      },
    );
  }
  testWidgets('explicit skip releases without erasing the selected photo', (
    tester,
  ) async {
    final photo = _ControlledPhoto();
    var releases = 0;
    await tester.pumpWidget(mount(image: photo, released: () => releases++));
    photo.show();
    // Deliver image stream, paint decoded frame, then materialize the skip control.
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    await tester.tap(find.text('Пропустить'));
    expect(releases, 1);
  });
  testWidgets(
    'missing / corrupt image falls back without the four-second hold',
    (tester) async {
      final photo = _ControlledPhoto();
      var releases = 0;
      await tester.pumpWidget(mount(image: photo, released: () => releases++));
      photo.frame.completeError(StateError('Missing file'));
      await tester.pump();
      await tester.pump();
      expect(releases, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('slow disk falls back to brand if there is no decoded frame', (
    tester,
  ) async {
    final photo = _ControlledPhoto();
    var releases = 0;
    await tester.pumpWidget(mount(image: photo, released: () => releases++));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(releases, 1);
  });
}

class _CounterMount extends StatefulWidget {
  const _CounterMount(this.created);
  final VoidCallback created;
  @override
  State<_CounterMount> createState() => _CounterMountState();
}

class _CounterMountState extends State<_CounterMount> {
  @override
  void initState() {
    super.initState();
    widget.created();
  }

  @override
  Widget build(BuildContext context) => const Text('Задачи');
}

class _ControlledPhoto extends ImageProvider<_ControlledPhoto> {
  final frame = Completer<ImageInfo>();
  @override
  Future<_ControlledPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    _ControlledPhoto key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(frame.future);
  void show() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const Color(0xFF415360), ui.BlendMode.src);
    final pic = recorder.endRecording();
    final img = pic.toImageSync(2, 2);
    pic.dispose();
    frame.complete(ImageInfo(image: img));
  }
}
