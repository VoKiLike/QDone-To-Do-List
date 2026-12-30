import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/voice_input.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';

/// Controlled microphone/recognizer boundary. These tests run Flutter pixels,
/// routing and task review; they never claim to measure speech accuracy/latency.
class FixtureVoice extends VoiceInput {
  bool permission = true, available = true;
  Object? startError;
  Completer<bool>? permissionProbe;
  final starts = <(int, bool)>[], stops = <int>[], cancels = <int>[];
  final stream = StreamController<VoiceInputEvent>.broadcast(sync: true);
  int get id => starts.last.$1;
  @override
  Future<bool> availability() async => available;
  @override
  Future<bool> hasPermission() async =>
      permissionProbe == null ? permission : await permissionProbe!.future;
  @override
  Future<void> start(int id, {bool requestPermission = true}) async {
    starts.add((id, requestPermission));
    if (startError case final e?) throw e;
  }

  @override
  Future<void> stop(int id) async => stops.add(id);
  @override
  Future<void> cancel(int id) async => cancels.add(id);
  @override
  Stream<VoiceInputEvent> get events => stream.stream;
  void event(String type, Map<String, Object> values, {int? session}) {
    stream.add(
      VoiceInputEvent.fromMap({'id': session ?? id, 'type': type, ...values}),
    );
  }

  void recording() => event('state', {'state': 'recording'});
  void transcript({
    String committed = '',
    String partial = '',
    bool done = false,
    int? session,
  }) {
    event('text', {
      'committed': committed,
      'partial': partial,
      'final': done,
    }, session: session);
    if (done) event('state', {'state': 'idle'}, session: session);
  }

  void spectrum(double phase, {double level = .78}) => event('audio', {
    'level': level,
    'bands': List.generate(
      20,
      (i) =>
          level *
          (.18 +
              .70 *
                  (math.sin(.82 * i + phase) * .55 +
                          math.cos(.17 * i - phase) * .45)
                      .abs()),
    ),
    'wave': List.generate(
      32,
      (i) => math.sin(i * .83 + phase) * math.cos(i * .19 - phase) * level,
    ),
  });

  /// Scripted 40 ms / 16 kHz PCM, reduced with the same RMS, signed
  /// peak envelope and Hann/Goertzel math as Android VoiceMeter. This does
  /// not use the microphone or test the actual native transport.
  void pcmTone(
    double amplitude,
    double frequency, {
    double phase = 0,
    bool harmonics = false,
  }) {
    const n = 640;
    const window = 256;
    final pcm = List<double>.generate(n, (i) {
      final angle = 2 * math.pi * frequency * i / 16000 + phase;
      final tone = harmonics
          ? .55 * math.sin(angle) +
                .30 * math.sin(2 * angle + .8) +
                .15 * math.sin(3.1 * angle + 1.7)
          : math.sin(angle);
      return tone * amplitude;
    }, growable: false);
    final level = math.sqrt(pcm.fold<double>(0, (a, v) => a + v * v) / n);
    final wave = List<double>.generate(48, (j) {
      final start = j * n ~/ 48;
      final end = math.max((j + 1) * n ~/ 48, start + 1);
      var peak = 0.0;
      for (var i = start; i < end; i++) {
        if (pcm[i].abs() > peak.abs()) peak = pcm[i];
      }
      return peak;
    });
    final bands = List<double>.generate(24, (j) {
      final hz = 100 * math.pow(70.0, j / 23.0);
      final coeff = 2 * math.cos(2 * math.pi * hz / 16000);
      var last = 0.0, previous = 0.0;
      for (var i = 0; i < window; i++) {
        final w = .5 - .5 * math.cos(2 * math.pi * i / (window - 1));
        final next = pcm[i] * w + coeff * last - previous;
        previous = last;
        last = next;
      }
      final power = math.max(
        0.0,
        last * last + previous * previous - coeff * previous * last,
      );
      return (math.sqrt(power) * 4 / window).clamp(0.0, 1.0);
    });
    event('audio', {'level': level, 'bands': bands, 'wave': wave});
  }

  // Deterministic isolated frequency peak for independent paint tests, not an actual microphone signal.
  void spectralPeak(
    double level,
    double center, {
    double phase = 0,
    double? harmonic,
  }) => event('audio', {
    'level': level,
    'bands': List.generate(
      24,
      (i) =>
          level *
          (.025 +
                  .975 * math.exp(-math.pow((i - center) / 2.0, 2)) +
                  (harmonic == null
                      ? 0.0
                      : .46 * math.exp(-math.pow((i - harmonic) / 2.8, 2))))
              .clamp(0.0, 1.0)
              .toDouble(),
    ),
    'wave': List.generate(
      48,
      (i) => level * math.sin(i * .68 + phase) * math.sin(i * .19 - phase),
    ),
  });
}

Finder noted(String id) => find.byKey(ValueKey(id));
Future<void> frames(WidgetTester t, [int n = 4]) async {
  await t.pump();
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> press(WidgetTester t, String id) async {
  final target = noted(id);
  expect(target, findsOneWidget, reason: 'control: $id');
  await t.ensureVisible(target);
  await t.tap(target);
  await frames(t);
}

TextEditingController composer(WidgetTester t) =>
    t.widget<TextField>(noted('assistant-note')).controller!;
Future<void> workspace(
  WidgetTester t,
  FixtureVoice voice, {
  bool auto = false,
  bool visible = true,
  int newChatRequest = 0,
  LocalConversationModel? model,
  int Function()? review,
  Future<bool> Function()? reviewWait,
}) async {
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.indigo(),
      home: Scaffold(
        body: AssistantWorkspace(
          voiceInput: voice,
          autoStartVoice: auto,
          voiceVisible: visible,
          newChatRequest: newChatRequest,
          model: model,
          clock: () => DateTime(2026, 12, 30, 18),
          onReview: (_) async {
            review?.call();
            return reviewWait != null ? await reviewWait() : false;
          },
          onSaveKeeper: (_, _) async {
            review?.call();
            return reviewWait != null ? await reviewWait() : false;
          },
        ),
      ),
    ),
  );
  await frames(t);
}
