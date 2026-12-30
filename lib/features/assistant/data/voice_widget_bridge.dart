import 'dart:async';

import 'package:flutter/services.dart';

/// Shared settings only; does not read or write chat/task/recording data.
class VoiceWidgetAppearance {
  const VoiceWidgetAppearance({this.theme = 'dark', this.transparency = .62});
  factory VoiceWidgetAppearance.fromMap(Map<Object?, Object?>? map) {
    final name = map?['theme'];
    final raw = map?['transparency'];
    return VoiceWidgetAppearance(
      theme: const {'light', 'dark', 'indigo', 'turquoise'}.contains(name)
          ? name as String
          : 'dark',
      transparency: raw is num && raw.isFinite
          ? raw.toDouble().clamp(0, 1).toDouble()
          : .62,
    );
  }
  final String theme;
  final double transparency;
}

/// The popup engine has no database or task services. Only the explicit
/// openKeeper gesture may put reviewed text into the process-local handoff.
abstract class VoiceWidgetBridge {
  const VoiceWidgetBridge();
  Future<VoiceWidgetAppearance> appearance();
  Future<bool> copy(String text);
  Future<bool> openKeeper(String text);
  Future<void> dismiss();
  Future<String?> consumeHandoff();
  Stream<void> get handoffs;
  Future<bool> requestPermission();
}

class AndroidVoiceWidgetBridge extends VoiceWidgetBridge {
  const AndroidVoiceWidgetBridge();
  static const _channel = MethodChannel('qdone/voice_widget');
  static StreamController<void>? _notifications;

  @override
  Future<VoiceWidgetAppearance> appearance() async {
    try {
      return VoiceWidgetAppearance.fromMap(
        await _channel.invokeMapMethod<Object?, Object?>('appearance'),
      );
    } on PlatformException {
      return const VoiceWidgetAppearance();
    } on MissingPluginException {
      return const VoiceWidgetAppearance();
    }
  }

  Future<bool> _flag(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> copy(String text) => _flag('copy', {'text': text});
  @override
  Future<bool> openKeeper(String text) => _flag('openKeeper', {'text': text});
  @override
  Future<bool> requestPermission() => _flag('requestPermission');
  @override
  Future<void> dismiss() async {
    try {
      await _channel.invokeMethod<void>('dismiss');
    } on MissingPluginException {
      // Host tests and non-Android clients do not open the popup.
    } on PlatformException {
      // Native Activity owns final close and lifecycle cleanup.
    }
  }

  @override
  Future<String?> consumeHandoff() async {
    try {
      return await _channel.invokeMethod<String>('consumeHandoff');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Stream<void> get handoffs {
    // Ping contains no transcript. A new/cold page always polls the native
    // one-shot store, so notification loss or duplicates do not replay text.
    final controller = _notifications ??= StreamController<void>.broadcast();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onHandoff' && !controller.isClosed) {
        controller.add(null);
      }
    });
    return controller.stream;
  }
}
