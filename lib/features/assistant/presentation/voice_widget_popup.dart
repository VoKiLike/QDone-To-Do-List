import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/voice_input.dart';
import 'package:qdone/features/assistant/data/voice_widget_bridge.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_voice_spectrum.dart';

/// This standalone entrypoint intentionally does not mount QDoneApp,
/// initialize a task database, preferences or notification scheduling.
class VoiceWidgetPopupApp extends StatefulWidget {
  const VoiceWidgetPopupApp({
    super.key,
    this.bridge = const AndroidVoiceWidgetBridge(),
    this.voiceInput = const AndroidVoiceInput(),
  });
  final VoiceWidgetBridge bridge;
  final VoiceInput voiceInput;
  @override
  State<VoiceWidgetPopupApp> createState() => _VoiceWidgetPopupAppState();
}

class _VoiceWidgetPopupAppState extends State<VoiceWidgetPopupApp> {
  late final _appearance = widget.bridge.appearance();
  @override
  Widget build(BuildContext context) => FutureBuilder<VoiceWidgetAppearance>(
    future: _appearance,
    builder: (context, snap) {
      final appearance = snap.data ?? const VoiceWidgetAppearance();
      final theme = switch (appearance.theme) {
        'light' => AppTheme.light(),
        'indigo' => AppTheme.indigo(),
        'turquoise' => AppTheme.turquoise(),
        _ => AppTheme.dark(),
      };
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
        color: Colors.transparent,
        home: snap.connectionState == ConnectionState.done
            ? VoiceWidgetPopup(
                bridge: widget.bridge,
                voiceInput: widget.voiceInput,
                appearance: appearance,
              )
            : const ColoredBox(color: Colors.transparent),
      );
    },
  );
}

enum _VoicePopupStage { preparing, recording, finalizing, review, error }

/// One consciously opened widget window. Android owns the dimmed launcher and
/// permission dialog; the Flutter window stays transparent around the panel.
class VoiceWidgetPopup extends StatefulWidget {
  const VoiceWidgetPopup({
    super.key,
    this.voiceInput = const AndroidVoiceInput(),
    this.bridge = const AndroidVoiceWidgetBridge(),
    this.appearance = const VoiceWidgetAppearance(),
  });
  final VoiceInput voiceInput;
  final VoiceWidgetBridge bridge;
  final VoiceWidgetAppearance appearance;
  @override
  State<VoiceWidgetPopup> createState() => _VoiceWidgetPopupState();
}

class _VoiceWidgetPopupState extends State<VoiceWidgetPopup>
    with WidgetsBindingObserver {
  static int _nextSession = 0;
  final _text = TextEditingController();
  final _spectrum = ValueNotifier(const KeeperVoiceSpectrumFrame());
  final _clock = Stopwatch();
  StreamSubscription<VoiceInputEvent>? _events;
  Timer? _timer, _watchdog;
  int? _session;
  bool _closed = false;
  bool _sending = false;
  bool _copying = false;
  bool _final = false;
  bool _truncated = false;
  String _committed = '', _partial = '';
  String? _notice;
  _VoicePopupStage _stage = _VoicePopupStage.preparing;

  String get _speech =>
      [_committed.trim(), _partial.trim()].where((v) => v.isNotEmpty).join(' ');
  bool get _capture =>
      _stage == _VoicePopupStage.preparing ||
      _stage == _VoicePopupStage.recording ||
      _stage == _VoicePopupStage.finalizing;
  bool get _canSend =>
      !_sending &&
      !_copying &&
      _text.text.trim().isNotEmpty &&
      _text.text.length <= TaskSuggestion.maxInputLength;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Opening via the widget is the user's explicit mic action. Never start
    // again merely because the Activity becomes visible after backgrounding.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    if (_closed || _session != null) return;
    final id = ++_nextSession;
    setState(() {
      _session = id;
      _stage = _VoicePopupStage.preparing;
      _notice = null;
      _final = false;
      _truncated = false;
      _committed = _partial = '';
      _text.clear();
    });
    _spectrum.value = const KeeperVoiceSpectrumFrame();
    _clock.reset();
    _watch(id, const Duration(seconds: 45));
    try {
      final available = await widget.voiceInput.availability();
      if (!mounted || _session != id) return;
      if (!available) {
        _fail(id, 'Голосовой ввод недоступен на этом устройстве.');
        return;
      }
      _events ??= widget.voiceInput.events.listen(
        _onEvent,
        onError: (Object _) {
          final current = _session;
          if (current != null) {
            _fail(current, 'Не удалось получить результат распознавания.');
          }
        },
      );
      await widget.voiceInput.start(id);
    } on PlatformException catch (e) {
      _fail(id, _error(e.code));
    } catch (_) {
      _fail(id, 'Не удалось начать запись.');
    }
  }

  String _error(String code) => switch (code) {
    'permission_denied' || 'permission_permanently_denied' =>
      'Нет доступа к микрофону. Разрешите его в настройках QDone.',
    'busy' => 'Предыдущая запись ещё завершается. Попробуйте снова.',
    'unavailable' ||
    'model_unavailable' => 'Голосовой ввод недоступен на этом устройстве.',
    _ => 'Не удалось распознать речь. Попробуйте снова.',
  };

  void _watch(int id, Duration duration) {
    _watchdog?.cancel();
    _watchdog = Timer(
      duration,
      () => _fail(id, 'Голосовой ввод не ответил. Попробуйте снова.'),
    );
  }

  void _onEvent(VoiceInputEvent event) {
    if (!mounted || _closed || _session != event.id) return;
    switch (event.type) {
      case 'audio':
        if (_stage == _VoicePopupStage.recording) {
          _spectrum.value = KeeperVoiceSpectrumFrame(
            level: event.level,
            bands: event.bands,
            waveform: event.wave,
          );
        }
      case 'text':
        if (_final) return;
        setState(() {
          _committed = event.committed;
          _partial = event.partial;
          _final = event.isFinal;
        });
      case 'state':
        switch (event.state) {
          case 'recording':
            if (_stage != _VoicePopupStage.preparing) return;
            _watchdog?.cancel();
            _clock.start();
            _timer = Timer.periodic(const Duration(seconds: 1), (_) {
              if (mounted && _session == event.id) setState(() {});
            });
            setState(() => _stage = _VoicePopupStage.recording);
          case 'finalizing':
            _timer?.cancel();
            _clock.stop();
            setState(() => _stage = _VoicePopupStage.finalizing);
            _watch(event.id, const Duration(seconds: 30));
          case 'idle':
            if (_final) {
              _review();
            } else {
              _fail(event.id, 'Запись завершилась без результата.');
            }
        }
      case 'error':
        _fail(event.id, _error(event.code));
    }
  }

  Future<void> _finish() async {
    final id = _session;
    if (id == null || _stage != _VoicePopupStage.recording) return;
    setState(() => _stage = _VoicePopupStage.finalizing);
    _clock.stop();
    _timer?.cancel();
    _watch(id, const Duration(seconds: 30));
    try {
      await widget.voiceInput.stop(id);
    } catch (_) {
      _fail(id, 'Не удалось завершить запись.');
    }
  }

  void _review() {
    final raw = _speech;
    final buffer = StringBuffer();
    for (final grapheme in raw.characters) {
      if (buffer.length + grapheme.length > TaskSuggestion.maxInputLength) {
        break;
      }
      buffer.write(grapheme);
    }
    final result = buffer.toString();
    _session = null;
    _timer?.cancel();
    _watchdog?.cancel();
    _clock.stop();
    _spectrum.value = const KeeperVoiceSpectrumFrame();
    setState(() {
      _committed = _partial = '';
      _truncated = result.length < raw.length;
      _text.value = TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: result.length),
      );
      _stage = _VoicePopupStage.review;
      _notice = _truncated
          ? 'Достигнут предел сообщения. Часть диктовки не поместилась в поле ввода.'
          : (result.isEmpty
                ? 'Речь не распознана. Можно ввести текст вручную.'
                : null);
    });
  }

  Future<void> _cancelNative(int id) async {
    try {
      await widget.voiceInput.cancel(id);
    } catch (_) {}
  }

  void _invalidate() {
    final id = _session;
    _session = null;
    _timer?.cancel();
    _watchdog?.cancel();
    _clock.stop();
    if (id != null) unawaited(_cancelNative(id));
  }

  void _fail(int id, String problem) {
    if (!mounted || _session != id) return;
    _invalidate();
    _spectrum.value = const KeeperVoiceSpectrumFrame();
    setState(() {
      _stage = _VoicePopupStage.error;
      _notice = problem;
      _committed = _partial = '';
    });
  }

  Future<void> _dismiss() async {
    if (_closed) return;
    _closed = true;
    _invalidate();
    _text.clear();
    _committed = _partial = '';
    await widget.bridge.dismiss();
  }

  Future<void> _copy() async {
    if (!_canSend) return;
    setState(() => _copying = true);
    bool ok = false;
    try {
      ok = await widget.bridge.copy(_text.text.trim());
    } catch (_) {}
    if (mounted && !_closed) {
      setState(() {
        _copying = false;
        _notice = ok ? 'Текст скопирован.' : 'Не удалось скопировать текст.';
      });
    }
  }

  Future<void> _openKeeper() async {
    if (!_canSend || _closed) return;
    final text = _text.text.trim();
    setState(() => _sending = true);
    bool ok = false;
    try {
      ok = await widget.bridge.openKeeper(text);
    } catch (_) {}
    if (!mounted || _closed) return;
    if (ok) {
      // Native consumes the one-shot handoff, launches main and owns finish.
      _closed = true;
      _text.clear();
      _committed = _partial = '';
    } else {
      setState(() {
        _sending = false;
        _notice = 'Не удалось открыть Кипер. Текст остался здесь.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed || _sending) return;
    // System microphone permission can momentarily make the Activity inactive;
    // real background/lock always invalidates the ephemeral session.
    if (state == AppLifecycleState.inactive &&
        _stage == _VoicePopupStage.preparing) {
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive && _capture)) {
      unawaited(_dismiss());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closed = true;
    _invalidate();
    unawaited(_events?.cancel());
    _spectrum.dispose();
    _text.dispose();
    super.dispose();
  }

  static const _radius = BorderRadius.only(
    topLeft: Radius.circular(20),
    topRight: Radius.circular(28),
    bottomLeft: Radius.circular(22),
    bottomRight: Radius.circular(17),
  );
  (Color, Color) get _gradient => switch (widget.appearance.theme) {
    'light' => (const Color(0xffe7e7e5), const Color(0xfffcfcfb)),
    'indigo' => (const Color(0xff4c2aa5), const Color(0xff754fdc)),
    'turquoise' => (const Color(0xff075467), const Color(0xff147e8e)),
    _ => (const Color(0xff10182b), const Color(0xff1d2a46)),
  };

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final density = 1 - widget.appearance.transparency.clamp(0.0, 1.0);
    final alpha = math.pow(density, 1.5).toDouble();
    final (a, b) = _gradient;
    // Native launcher dim is beneath this Activity, never over the spectrum.
    // Separate minimum ink wash guarantees contrast without a second setting
    // even if cross-window blur is unavailable or the wallpaper is bright.
    final ink = t.surface.withValues(alpha: t.isLight ? .67 : .28);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_dismiss());
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final width = math.min(
                390.0,
                math.max(0.0, bounds.maxWidth - 32),
              );
              final height = math.min(
                500.0,
                math.max(0.0, bounds.maxHeight - 22),
              );
              return Center(
                child: Container(
                  key: const ValueKey('voice-popup-panel'),
                  width: width,
                  constraints: BoxConstraints(maxHeight: height),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: _radius,
                    color: ink,
                    gradient: LinearGradient(
                      colors: [
                        Color.alphaBlend(a.withValues(alpha: alpha), ink),
                        Color.alphaBlend(b.withValues(alpha: alpha), ink),
                      ],
                    ),
                    border: Border.all(color: t.primary.withValues(alpha: .44)),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 3),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Image.asset(
                                'assets/images/qbix_q.png',
                                width: 23,
                                height: 23,
                                color: t.foreground,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.mic_none_rounded,
                                  color: t.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'QDone Voice',
                                  style: type.titleMedium,
                                ),
                              ),
                              Text(
                                'Локально',
                                style: type.labelMedium?.copyWith(
                                  color: t.subdued,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          if (_capture)
                            Flexible(
                              child: KeeperVoiceSpectrumPanel(
                                spectrum: _spectrum,
                                transcript: _committed,
                                partial: _partial,
                                phase: switch (_stage) {
                                  _VoicePopupStage.recording =>
                                    KeeperVoicePanelPhase.recording,
                                  _VoicePopupStage.finalizing =>
                                    KeeperVoicePanelPhase.finalizing,
                                  _ => KeeperVoicePanelPhase.starting,
                                },
                                onFinish: _finish,
                                onCancel: _dismiss,
                                onCopy: widget.bridge.copy,
                                elapsed: _clock.elapsed,
                              ),
                            )
                          else
                            Flexible(
                              child: SingleChildScrollView(
                                child: _stage == _VoicePopupStage.review
                                    ? _reviewBody(context)
                                    : _errorBody(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _reviewBody(BuildContext context) {
    final t = AppColors.tokens(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Проверьте текст', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 9),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: t.elevatedSurface.withValues(alpha: .85),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('voice-popup-review-text'),
                  controller: _text,
                  readOnly: _sending,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: TaskSuggestion.maxInputLength,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  onChanged: (value) => setState(() {
                    _notice = value.length > TaskSuggestion.maxInputLength
                        ? 'Сократите текст до 2000 символов.'
                        : null;
                  }),
                  decoration: const InputDecoration(
                    hintText: 'Распознанный текст',
                    counterText: '',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('voice-popup-copy'),
                onPressed: _canSend ? _copy : null,
                tooltip: 'Копировать',
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _notice ??
              'Можно отредактировать или скопировать. Задача ещё не создана.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: t.subdued),
        ),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              key: const ValueKey('voice-popup-dismiss'),
              onPressed: _sending ? null : _dismiss,
              child: const Text('Отмена'),
            ),
            TextButton.icon(
              key: const ValueKey('voice-popup-keeper'),
              onPressed: _canSend ? _openKeeper : null,
              icon: const Icon(Icons.arrow_forward_rounded, size: 17),
              label: const Text('В Кипер'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _errorBody(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(_notice ?? 'Голосовой ввод недоступен.'),
      ),
      OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            key: const ValueKey('voice-popup-dismiss'),
            onPressed: _dismiss,
            child: const Text('Закрыть'),
          ),
          TextButton(onPressed: _start, child: const Text('Повторить')),
        ],
      ),
    ],
  );
}
