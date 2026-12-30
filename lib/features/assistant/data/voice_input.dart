import 'package:flutter/services.dart';

/// Separate audio-to-text bridge. It cannot send a chat or save a task.
abstract class VoiceInput {
  const VoiceInput();
  Future<bool> availability();
  Future<bool> hasPermission();
  Future<void> start(int id, {bool requestPermission = true});
  Future<void> stop(int id);
  Future<void> cancel(int id);
  Stream<VoiceInputEvent> get events;
}

class VoiceInputEvent {
  const VoiceInputEvent({
    required this.id,
    required this.type,
    this.state = '',
    this.committed = '',
    this.partial = '',
    this.isFinal = false,
    this.level = 0,
    this.bands = const [],
    this.wave = const [],
    this.code = '',
    this.message = '',
  });

  factory VoiceInputEvent.fromMap(Map<dynamic, dynamic> map) {
    List<double> samples(String key, double lo, double hi, int max) {
      final value = map[key];
      if (value is! List) return const [];
      return List.unmodifiable(
        value
            .take(max)
            .whereType<num>()
            .map(
              (v) => v.isFinite ? v.toDouble().clamp(lo, hi).toDouble() : 0.0,
            ),
      );
    }

    String str(String key) => map[key] is String ? map[key] as String : '';
    final l = map['level'];
    return VoiceInputEvent(
      id: map['id'] is int ? map['id'] as int : -1,
      type: str('type'),
      state: str('state'),
      committed: str('committed'),
      partial: str('partial'),
      isFinal: map['final'] == true,
      level: l is num && l.isFinite ? l.toDouble().clamp(0, 1).toDouble() : 0,
      bands: samples('bands', 0, 1, 24),
      wave: samples('wave', -1, 1, 48),
      code: str('code'),
      message: str('message'),
    );
  }
  final int id;
  final String type, state, committed, partial, code, message;
  final bool isFinal;
  final double level;
  final List<double> bands, wave;
}

class AndroidVoiceInput extends VoiceInput {
  const AndroidVoiceInput();
  static const _methods = MethodChannel('qdone/voice_input');
  static const _events = EventChannel('qdone/voice_input/events');
  Future<bool> _flag(String name) async {
    try {
      return await _methods.invokeMethod<bool>(name) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> availability() => _flag('availability');
  @override
  Future<bool> hasPermission() => _flag('hasPermission');
  @override
  Future<void> start(int id, {bool requestPermission = true}) =>
      _methods.invokeMethod<void>('start', {
        'id': id,
        'requestPermission': requestPermission,
      });
  @override
  Future<void> stop(int id) => _methods.invokeMethod<void>('stop', {'id': id});
  @override
  Future<void> cancel(int id) =>
      _methods.invokeMethod<void>('cancel', {'id': id});
  @override
  Stream<VoiceInputEvent> get events => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => VoiceInputEvent.fromMap(event as Map));
}
