import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/assistant/presentation/keeper_card_actions.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/keeper_task_query_service.dart';
import 'package:qdone/features/assistant/data/keeper_saved_action_service.dart';
import 'package:qdone/features/assistant/presentation/keeper_saved_action_card.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/assistant/presentation/chat_send_arrow.dart';
import 'package:qdone/features/assistant/data/local_chat_store.dart';
import 'package:qdone/features/assistant/data/assistant_host.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/features/assistant/presentation/keeper_sheet.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/keeper_batch.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/chat_surfaces.dart';
import 'package:qdone/features/assistant/presentation/edit_chat_draft.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import 'package:qdone/features/assistant/data/voice_input.dart';
import 'package:qdone/features/assistant/data/voice_widget_bridge.dart';
import 'package:qdone/features/assistant/presentation/keeper_voice_spectrum.dart';

/// Null means no weights or runtime, not a secretly hosted model.
final keeperInstallationProvider =
    FutureProvider.autoDispose<KeeperInstallation>((ref) {
      const bridge = KeeperBridge();
      ref.onDispose(() => unawaited(bridge.release()));
      return bridge.installation();
    });
final keeperStatusProvider = FutureProvider.autoDispose<KeeperAvailability>(
  (ref) async =>
      (await ref.watch(keeperInstallationProvider.future)).availability,
);
final localChatModelProvider = Provider.autoDispose<LocalConversationModel?>(
  (ref) =>
      ref.watch(keeperStatusProvider).valueOrNull == KeeperAvailability.ready
      ? KeeperLiteModel(
          const KeeperBridge(),
          version: ref.watch(keeperInstallationProvider).valueOrNull?.version,
        )
      : null,
);
final voiceInputProvider = Provider<VoiceInput>(
  (_) => const AndroidVoiceInput(),
);

final voiceWidgetBridgeProvider = Provider<VoiceWidgetBridge>(
  (_) => const AndroidVoiceWidgetBridge(),
);

final voiceAvailabilityProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await ref.watch(voiceInputProvider).availability();
  } catch (_) {
    return false;
  }
});

final localChatStoreProvider = Provider<LocalChatStore>(
  (ref) => LocalChatStore(ref.watch(sharedPreferencesProvider)),
);

/// A drawer action works whether the chat branch is already mounted or not.
final assistantNewChatSignalProvider = StateProvider<int>((_) => 0);

class LocalAssistantPage extends ConsumerWidget {
  const LocalAssistantPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    return AssistantWorkspace(
      model: ref.watch(localChatModelProvider),
      availability: ref.watch(keeperStatusProvider).valueOrNull,
      onOpenSettings: () => context.push('/menu/keeper-settings'),
      store: ref.watch(localChatStoreProvider),
      newChatRequest: ref.watch(assistantNewChatSignalProvider),
      onConsumed: (id) {
        final signal = ref.read(assistantNewChatSignalProvider.notifier);
        if (signal.state == id) signal.state = 0;
      },
      queryTasks: (input, now) => KeeperTaskQueryService.fromRepository(
        ref.read(taskRepositoryProvider),
      ).reply(input, localNow: now),
      querySavedTasks: (input, now, hasOpenDraft) =>
          KeeperSavedActionService.fromRepository(
            ref.read(taskRepositoryProvider),
          ).prepare(input, localNow: now, hasOpenDraft: hasOpenDraft),
      applySavedTask: (action, isCurrent) => ref
          .read(tasksControllerProvider.notifier)
          .applyReviewed(action, isCurrent: isCurrent),
      coincidentCount: (due, now, excludeId) async {
        final matches = await KeeperTaskQueryService.fromRepository(
          ref.read(taskRepositoryProvider),
        ).coincidentTasks(due, localNow: now);
        return matches.where((task) => task.id != excludeId).length;
      },
      onReview: (draft) => KeeperCardActions.edit(context, ref, draft),
      onSaveKeeper: (draft, isCurrent) => KeeperCardActions.save(
        context,
        ref,
        draft,
        settings,
        isCurrent: isCurrent,
      ),
      onEditKeeper: (draft, isCurrent) =>
          KeeperCardActions.edit(context, ref, draft, isCurrent: isCurrent),
      onSaveBatchKeeper: (draft, isCurrent, creationId) =>
          KeeperCardActions.save(
            context,
            ref,
            draft,
            settings,
            isCurrent: isCurrent,
            creationId: creationId,
          ),
      onEditBatchKeeper: (draft, isCurrent, creationId) =>
          KeeperCardActions.edit(
            context,
            ref,
            draft,
            isCurrent: isCurrent,
            creationId: creationId,
          ),
      defaultReminderMinutes: settings.notificationsEnabled
          ? settings.defaultReminderMinutes
          : -1,
      motionStyle: settings.keeperMotionStyle,
      voiceInput: ref.watch(voiceInputProvider),
      voiceWidgetBridge: ref.watch(voiceWidgetBridgeProvider),
      autoStartVoice: settings.autoStartVoice,
    );
  }
}

class AssistantWorkspace extends StatefulWidget {
  const AssistantWorkspace({
    super.key,
    this.model,
    this.availability,
    this.onOpenSettings,
    this.assistantHost = const AndroidAssistantHost(),
    this.store,
    this.newChatRequest = 0,
    this.onConsumed,
    required this.onReview,
    this.onSaveKeeper,
    this.onEditKeeper,
    this.onSaveBatchKeeper,
    this.onEditBatchKeeper,
    this.queryTasks,
    this.querySavedTasks,
    this.applySavedTask,
    this.coincidentCount,
    this.defaultReminderMinutes = 15,
    this.motionStyle = KeeperMotionStyle.qbix,
    this.clock = DateTime.now,
    this.voiceInput = const AndroidVoiceInput(),
    this.voiceWidgetBridge,
    this.autoStartVoice = false,
    this.voiceVisible = true,
  });
  final LocalConversationModel? model;
  final KeeperAvailability? availability;
  final VoidCallback? onOpenSettings;
  final AssistantHost assistantHost;
  final LocalChatStore? store;
  final int newChatRequest;
  final ValueChanged<int>? onConsumed;
  final Future<bool> Function(TaskSuggestion draft) onReview;
  final Future<bool> Function(TaskSuggestion draft, bool Function() isCurrent)?
  onSaveKeeper;
  final Future<bool> Function(TaskSuggestion draft, bool Function() isCurrent)?
  onEditKeeper;
  final Future<bool> Function(
    TaskSuggestion draft,
    bool Function() isCurrent,
    String creationId,
  )? onSaveBatchKeeper,
      onEditBatchKeeper;
  final Future<LocalReply?> Function(String input, DateTime localNow)?
  queryTasks;
  final Future<KeeperSavedResponse?> Function(
    String input,
    DateTime localNow,
    bool hasOpenDraft,
  )?
  querySavedTasks;
  final Future<bool> Function(
    TaskReviewedAction action,
    bool Function() isCurrent,
  )?
  applySavedTask;
  final Future<int> Function(
    DateTime due,
    DateTime localNow,
    String? excludeId,
  )?
  coincidentCount;
  final int defaultReminderMinutes;
  final KeeperMotionStyle motionStyle;
  final DateTime Function() clock;
  final VoiceInput voiceInput;
  final VoiceWidgetBridge? voiceWidgetBridge;
  final bool autoStartVoice;
  final bool voiceVisible;
  @override
  State<AssistantWorkspace> createState() => _AssistantWorkspaceState();
}

class _AssistantWorkspaceState extends State<AssistantWorkspace>
    with WidgetsBindingObserver {
  late final _store = widget.store ?? LocalChatStore.memory();
  late ChatThread _thread;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  ChatStopToken? _stop;
  String? _pending;
  String? _problem;
  bool _reviewing = false;
  bool _typed = false;

  // Handoff is a user-authorized text submission from the private widget
  // popup, not a model command. Native owns the one-shot process-local token.
  StreamSubscription<void>? _widgetHandoffEvents;
  bool _handoffRequested = false;
  bool _handoffScheduled = false;
  bool _handoffPolling = false;
  bool _historyOpen = false;
  String? _queuedHandoff;
  final Map<String, ({ChatThread thread, TextEditingValue value})>
  _protectedComposers = {};
  bool get _handoffSafe => mounted && _voiceVisible && !_pendingOrEditing;
  bool get _pendingOrEditing =>
      _pending != null || _reviewing || _voiceActive || _historyOpen;
  bool get _handoffCapacity =>
      _store.summaries.length < LocalChatStore.maxThreads &&
      (_text.text.isEmpty ||
          _protectedComposers.containsKey(_thread.id) ||
          _protectedComposers.length < LocalChatStore.maxThreads);
  bool get _handoffModelReady =>
      widget.model != null ||
      (widget.availability != null &&
          widget.availability != KeeperAvailability.ready);

  void _listenWidgetHandoff() {
    final bridge = widget.voiceWidgetBridge;
    if (bridge == null) return;
    _widgetHandoffEvents = bridge.handoffs.listen(
      (_) => _wakeHandoff(),
      onError: (Object _) {},
    );
    _wakeHandoff();
  }

  void _wakeHandoff() {
    if (widget.voiceWidgetBridge == null) return;
    _handoffRequested = true;
    _scheduleHandoff();
  }

  void _scheduleHandoff() {
    if (!_handoffRequested && _queuedHandoff == null) return;
    if (!_handoffSafe ||
        !_handoffModelReady ||
        _handoffScheduled ||
        _handoffPolling) {
      return;
    }
    // Never consume another native token while the queue is occupied.
    if (_queuedHandoff != null && !_handoffCapacity) return;
    _handoffScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handoffScheduled = false;
      if (mounted) unawaited(_drainHandoff());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _drainHandoff() async {
    final bridge = widget.voiceWidgetBridge;
    if (bridge == null ||
        !_handoffSafe ||
        !_handoffModelReady ||
        _handoffPolling) {
      return;
    }
    _handoffPolling = true;
    try {
      if (_queuedHandoff == null && _handoffRequested) {
        _handoffRequested = false;
        final received = await bridge.consumeHandoff();
        if (!mounted || !identical(bridge, widget.voiceWidgetBridge)) return;
        if (received != null) {
          final trimmed = received.trim();
          if (trimmed.isEmpty ||
              received.length > TaskSuggestion.maxInputLength) {
            setState(
              () => _problem =
                  'Голосовая запись недоступна или превышает предел сообщения.',
            );
            return;
          }
          // If the route/visibility changed during the platform call, keep
          // the consumed text in RAM until the next eligible assistant frame.
          _queuedHandoff = trimmed;
        }
      }
      final input = _queuedHandoff;
      if (input == null || !_handoffSafe || !_handoffModelReady) return;
      if (!_handoffCapacity) {
        setState(
          () => _problem =
              'Голосовая запись ожидает. Освободите место в истории диалогов.',
        );
        return;
      }
      // A fresh history prevents a standalone widget message from being
      // interpreted as an implicit correction to an existing draft/review.
      // Preserve unrelated unsent text and selection in memory, retrievable
      // by the explicit return action or normal history selection.
      _visibilityRevision++;
      _voiceAutoThread = null;
      if (_thread.turns.isNotEmpty || _text.text.isNotEmpty) {
        _bookmarkComposer();
        _switch(ChatThread.empty());
      }
      _queuedHandoff = null;
      // Text is now visible/editable; the explicit «В Кипер» tap already
      // authorized submitting it. No task mutation or implicit save path.
      _useText(input);
      if (widget.model == null) {
        setState(
          () => _problem =
              'Кипер недоступен. Голосовая запись осталась в поле ввода.',
        );
      } else {
        unawaited(_send());
      }
    } catch (_) {
      if (mounted) {
        setState(() => _problem = 'Не удалось получить голосовую запись.');
      }
    } finally {
      _handoffPolling = false;
      if (mounted) {
        _scheduleHandoff();
        if (_queuedHandoff == null && !_handoffRequested) _tryAutoVoice();
      }
    }
  }

  void _bookmarkComposer() {
    if (_text.text.isEmpty) return;
    _protectedComposers[_thread.id] = (
      thread: _thread,
      value: _text.value.copyWith(composing: TextRange.empty),
    );
  }

  void _returnProtectedComposer() {
    if (_pendingOrEditing || _protectedComposers.isEmpty) return;
    final id = _protectedComposers.keys.first;
    final target = _protectedComposers[id]!;
    ChatThread? thread;
    try {
      thread = _store.load(id);
    } on FormatException catch (error) {
      setState(() => _problem = error.message);
      return;
    }
    // An empty unsent conversation has no history row yet.
    thread ??= target.thread;
    _bookmarkComposer();
    _switch(thread);
  }

  static int _nextVoiceSession = 0;
  int? _voiceSession;
  bool _voiceAvailable = false;
  bool _voiceRouteVisible = true;
  bool _voiceForeground = true;
  bool _voiceFinal = false;
  bool _voiceOverflow = false;
  String? _voiceAutoThread;
  int _visibilityRevision = 0;
  String _voiceCommitted = '', _voicePartial = '';
  TextEditingValue? _voiceOriginal;
  KeeperVoicePanelPhase _voicePhase = KeeperVoicePanelPhase.starting;
  final _voiceSpectrum = ValueNotifier(const KeeperVoiceSpectrumFrame());
  final _voiceClock = Stopwatch();
  Timer? _voiceTick;
  Timer? _voiceWatchdog;
  StreamSubscription<VoiceInputEvent>? _voiceEvents;
  bool get _voiceActive => _voiceSession != null;
  bool get _voiceVisible =>
      widget.voiceVisible && _voiceRouteVisible && _voiceForeground;

  Future<void> _prepareVoice() async {
    final input = widget.voiceInput;
    try {
      final available = await input.availability();
      if (!mounted ||
          !identical(widget.voiceInput, input) ||
          !available ||
          _voiceEvents != null) {
        return;
      }
      _voiceEvents = input.events.listen(
        _onVoiceEvent,
        onError: (Object _) {
          final id = _voiceSession;
          if (id != null) _voiceFailed(id, 'Голосовой ввод недоступен.');
        },
      );
      setState(() => _voiceAvailable = true);
      _tryAutoVoice();
    } catch (_) {
      // Text entry remains available on unsupported platforms.
    }
  }

  void _tryAutoVoice() {
    final request = _voiceAutoThread;
    if (request == null ||
        !_voiceVisible ||
        !_voiceAvailable ||
        _handoffPolling ||
        _queuedHandoff != null ||
        _handoffRequested) {
      return;
    }
    _voiceAutoThread = null;
    if (!widget.autoStartVoice ||
        request != _thread.id ||
        _text.text.isNotEmpty ||
        _voiceActive ||
        _pending != null ||
        _reviewing) {
      return;
    }
    unawaited(_autoVoice(request, _visibilityRevision));
  }

  Future<void> _autoVoice(String thread, int revision) async {
    try {
      if (!await widget.voiceInput.hasPermission()) return;
      if (!mounted ||
          revision != _visibilityRevision ||
          _handoffPolling ||
          _handoffRequested ||
          _queuedHandoff != null ||
          _thread.id != thread ||
          !_voiceVisible ||
          _text.text.isNotEmpty ||
          !widget.autoStartVoice ||
          _voiceActive ||
          _pending != null ||
          _reviewing) {
        return;
      }
      await _startVoice(requestPermission: false);
    } catch (_) {
      /* explicit mic remains available */
    }
  }

  Future<void> _startVoice({bool requestPermission = true}) async {
    if (!_voiceAvailable ||
        !_voiceVisible ||
        _voiceActive ||
        _pending != null ||
        _reviewing) {
      return;
    }
    final id = ++_nextVoiceSession;
    final original = _text.value.copyWith(composing: TextRange.empty);
    _focus.unfocus();
    setState(() {
      _voiceSession = id;
      _voiceOriginal = original;
      _voiceCommitted = _voicePartial = '';
      _voiceFinal = false;
      _voiceOverflow = false;
      _voicePhase = KeeperVoicePanelPhase.starting;
      _problem = null;
    });
    _voiceSpectrum.value = const KeeperVoiceSpectrumFrame();
    _voiceClock.reset();
    _watchVoice(id, const Duration(seconds: 45));
    try {
      await widget.voiceInput.start(id, requestPermission: requestPermission);
    } on PlatformException catch (error) {
      _voiceFailed(id, _voiceError(error.code));
    } catch (_) {
      _voiceFailed(id, 'Не удалось начать голосовой ввод.');
    }
  }

  String _voiceError(String code) => switch (code) {
    'permission_denied' || 'permission_permanently_denied' =>
      'Нет доступа к микрофону. Разрешите его в настройках Android или продолжите ввод с клавиатуры.',
    'busy' => 'Предыдущая запись ещё завершается. Попробуйте чуть позже.',
    'unavailable' || 'model_unavailable' =>
      'Голосовой ввод недоступен. Продолжите ввод с клавиатуры.',
    'decoder_overload' =>
      'Не удалось обработать речь вовремя. Попробуйте ещё раз или продолжите ввод с клавиатуры.',
    _ =>
      'Не удалось распознать речь. Попробуйте снова или продолжите ввод с клавиатуры.',
  };

  void _watchVoice(int id, Duration duration) {
    _voiceWatchdog?.cancel();
    _voiceWatchdog = Timer(
      duration,
      () => _voiceFailed(id, 'Голосовой ввод не ответил. Попробуйте снова.'),
    );
  }

  void _onVoiceEvent(VoiceInputEvent event) {
    if (!mounted || event.id != _voiceSession) return;
    if (!_voiceVisible) {
      _cancelVoice();
      return;
    }
    switch (event.type) {
      case 'audio':
        if (_voicePhase == KeeperVoicePanelPhase.recording) {
          _voiceSpectrum.value = KeeperVoiceSpectrumFrame(
            level: event.level,
            bands: event.bands,
            waveform: event.wave,
          );
        }
      case 'text':
        if (_voiceFinal) return;
        final original = _voiceOriginal;
        if (original == null) return;
        setState(() {
          _voiceCommitted = event.committed;
          _voicePartial = event.partial;
          _voiceFinal = event.isFinal;
          _voiceOverflow = false;
          final spoken = [
            _voiceCommitted.trim(),
            _voicePartial.trim(),
          ].where((v) => v.isNotEmpty).join(' ');
          _text.value = _insertVoice(original, spoken);
          _typed = _text.text.trim().isNotEmpty;
        });
      case 'state':
        switch (event.state) {
          case 'recording':
            // Duplicate or out-of-order state events cannot re-open a finishing session.
            if (_voicePhase != KeeperVoicePanelPhase.starting) return;
            _voiceWatchdog?.cancel();
            _voiceClock.start();
            _voiceTick = Timer.periodic(const Duration(seconds: 1), (_) {
              if (mounted && _voiceSession == event.id) setState(() {});
            });
            setState(() => _voicePhase = KeeperVoicePanelPhase.recording);
          case 'finalizing':
            _voiceClock.stop();
            _voiceTick?.cancel();
            setState(() => _voicePhase = KeeperVoicePanelPhase.finalizing);
            _watchVoice(event.id, const Duration(seconds: 30));
          case 'idle':
            _endVoice(restore: !_voiceFinal);
        }
      case 'error':
        _voiceFailed(event.id, _voiceError(event.code));
    }
  }

  TextEditingValue _insertVoice(TextEditingValue original, String spoken) {
    if (spoken.isEmpty) return original;
    final selection = original.selection;
    final start = selection.isValid && selection.end <= original.text.length
        ? selection.start
        : original.text.length;
    final end = selection.isValid && selection.end <= original.text.length
        ? selection.end
        : original.text.length;
    final prefix = original.text.substring(0, start);
    final suffix = original.text.substring(end);
    final room = TaskSuggestion.maxInputLength - prefix.length - suffix.length;
    _voiceOverflow = false;
    if (room <= 0) {
      _voiceOverflow = true;
      return original;
    }
    final withSpacing =
        '${prefix.isNotEmpty && !RegExp(r'\s$').hasMatch(prefix) ? ' ' : ''}$spoken${suffix.isNotEmpty && !RegExp(r'^\s').hasMatch(suffix) ? ' ' : ''}';
    final buffer = StringBuffer();
    for (final grapheme in withSpacing.characters) {
      if (buffer.length + grapheme.length > room) break;
      buffer.write(grapheme);
    }
    final inserted = buffer.toString();
    _voiceOverflow = inserted.length < withSpacing.length;
    return TextEditingValue(
      text: prefix + inserted + suffix,
      selection: TextSelection.collapsed(
        offset: prefix.length + inserted.length,
      ),
    );
  }

  Future<void> _finishVoice() async {
    final id = _voiceSession;
    if (id == null || _voicePhase != KeeperVoicePanelPhase.recording) return;
    _voiceClock.stop();
    _voiceTick?.cancel();
    setState(() => _voicePhase = KeeperVoicePanelPhase.finalizing);
    _watchVoice(id, const Duration(seconds: 30));
    try {
      await widget.voiceInput.stop(id);
    } catch (_) {
      _voiceFailed(id, 'Не удалось завершить голосовой ввод.');
    }
  }

  void _endVoice({required bool restore, String? problem}) {
    final original = _voiceOriginal;
    _voiceTick?.cancel();
    _voiceWatchdog?.cancel();
    _voiceClock.stop();
    setState(() {
      _voiceSession = null;
      _voiceOriginal = null;
      _voiceCommitted = _voicePartial = '';
      if (restore && original != null) _text.value = original;
      _typed = _text.text.trim().isNotEmpty;
      if (problem != null) {
        _problem = problem;
      } else if (!restore && _voiceOverflow) {
        _problem =
            'Достигнут предел сообщения. Часть диктовки не поместилась в поле ввода.';
      }
    });
    _voiceSpectrum.value = const KeeperVoiceSpectrumFrame();
  }

  Future<void> _nativeVoiceCancel(VoiceInput input, int id) async {
    try {
      await input.cancel(id);
    } catch (_) {
      /* stale session ignored */
    }
  }

  void _cancelVoice({String? problem}) {
    final id = _voiceSession;
    if (id == null) return;
    _endVoice(restore: true, problem: problem);
    unawaited(_nativeVoiceCancel(widget.voiceInput, id));
  }

  void _voiceFailed(int id, String problem) {
    if (!mounted || id != _voiceSession) return;
    _cancelVoice(problem: problem);
  }

  // In-memory capability bound to one conversation/turn. Never deserialize
  // a stale saved-row approval from the transcript.
  KeeperSavedResponse? _savedResponse;
  KeeperSavedCandidate? _selectedSavedTask;
  String? _savedTurnId;

  void _clearSavedAction() {
    _savedResponse = null;
    _selectedSavedTask = null;
    _savedTurnId = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_prepareVoice());
    try {
      _thread = _store.load(_store.active) ?? ChatThread.empty();
    } on FormatException catch (e) {
      _thread = ChatThread.empty();
      _problem = e.message;
    }
    _consume();
    _listenWidgetHandoff();
  }

  @override
  void didUpdateWidget(AssistantWorkspace old) {
    super.didUpdateWidget(old);
    if (old.newChatRequest != widget.newChatRequest) _consume();
    if (!identical(old.voiceWidgetBridge, widget.voiceWidgetBridge)) {
      unawaited(_widgetHandoffEvents?.cancel());
      _widgetHandoffEvents = null;
      _listenWidgetHandoff();
    }
    _scheduleHandoff();
    if (!identical(old.voiceInput, widget.voiceInput)) {
      _visibilityRevision++;
      _voiceAutoThread = null;
      final id = _voiceSession;
      if (id != null) {
        _endVoice(restore: true);
        unawaited(_nativeVoiceCancel(old.voiceInput, id));
      }
      _voiceAvailable = false;
      final subscription = _voiceEvents;
      _voiceEvents = null;
      unawaited(_replaceVoiceSubscription(subscription));
    }
    if (!widget.voiceVisible) {
      _visibilityRevision++;
      _voiceAutoThread = null;
      _cancelVoice();
    }
    if (!widget.autoStartVoice) _voiceAutoThread = null;
  }

  Future<void> _replaceVoiceSubscription(
    StreamSubscription<VoiceInputEvent>? old,
  ) async {
    await old?.cancel();
    if (mounted) await _prepareVoice();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // IndexedStack retains the widget when the chat destination is offstage.
    final activePage =
        TickerMode.of(context) && ModalRoute.isCurrentOf(context) != false;
    final sidebarOpened = QDoneSidebarButton.isOpened(context);
    final wasVisible = _voiceRouteVisible;
    _voiceRouteVisible = activePage && !sidebarOpened;
    if (!_voiceRouteVisible) {
      if (wasVisible) _visibilityRevision++;
      if (!activePage) _voiceAutoThread = null;
      _cancelVoice();
    } else {
      if (!wasVisible) _wakeHandoff();
      if (_voiceAutoThread != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tryAutoVoice();
        });
      }
      _scheduleHandoff();
    }
  }

  void _consume() {
    final n = widget.newChatRequest;
    if (n == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.newChatRequest != n) return;
      widget.onConsumed?.call(n);
      if (n < 0) {
        unawaited(_history());
      } else {
        _newChat();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_widgetHandoffEvents?.cancel());
    _queuedHandoff = null;
    _protectedComposers.clear();
    final voiceId = _voiceSession;
    _voiceSession = null;
    if (voiceId != null) {
      unawaited(_nativeVoiceCancel(widget.voiceInput, voiceId));
    }
    _voiceTick?.cancel();
    _voiceWatchdog?.cancel();
    _voiceClock.stop();
    unawaited(_voiceEvents?.cancel());
    _voiceSpectrum.dispose();
    _stop?.cancel();
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _record(Future<void> operation) async {
    try {
      await operation;
    } catch (_) {
      if (mounted) {
        setState(
          () => _problem =
              'Не удалось сохранить историю на устройстве. Проверьте свободное место.',
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _voiceForeground =
        state == AppLifecycleState.resumed ||
        (state == AppLifecycleState.inactive &&
            _voicePhase == KeeperVoicePanelPhase.starting &&
            _voiceActive);
    if (!_voiceForeground) {
      _visibilityRevision++;
      _voiceAutoThread = null;
      _cancelVoice();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Cancel pending local lookup as well as native inference. Never let a
      // deferred query repopulate a review after the app left the foreground.
      if (_savedResponse != null) setState(_clearSavedAction);
      _cancel();
      if (state == AppLifecycleState.paused &&
          widget.model is KeeperLiteModel) {
        unawaited(const KeeperBridge().release());
      }
    }
    if (state == AppLifecycleState.resumed) _wakeHandoff();
  }

  void _switch(ChatThread thread) {
    _voiceAutoThread = null;
    _cancelVoice();
    _cancel();
    final protected = _protectedComposers.remove(thread.id);
    if (protected != null) {
      _text.value = protected.value;
    } else {
      _text.clear();
    }
    _focus.unfocus();
    setState(() {
      _thread = thread;
      _clearSavedAction();
      _typed = _text.text.trim().isNotEmpty;
      _problem = null;
    });
    unawaited(_record(_store.select(thread.turns.isEmpty ? null : thread.id)));
    _scrollToLatest();
  }

  void _newChat() {
    if (_reviewing) return;
    _switch(ChatThread.empty());
    if (widget.autoStartVoice) {
      _voiceAutoThread = _thread.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tryAutoVoice();
      });
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _useText(String text) {
    if (_voiceActive) return;
    _visibilityRevision++;
    _voiceAutoThread = null;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _typed = text.trim().isNotEmpty);
  }

  void _cancel() {
    final id = _pending;
    if (id == null) return;
    _stop?.cancel();
    final old = _thread.turns.firstWhere((t) => t.id == id);
    setState(() {
      _thread = _thread.replace(old.update(kind: ChatTurnKind.stopped));
      _pending = null;
      _stop = null;
    });
    unawaited(_record(_store.save(_thread)));
  }

  Future<void> _send() async {
    if (_pending != null || _reviewing || _voiceActive) return;
    _visibilityRevision++;
    _voiceAutoThread = null;
    final input = _text.text.trim();
    if (input.isEmpty) return;
    if (_thread.turns.length >= LocalChatStore.maxTurns) {
      setState(
        () => _problem =
            'Диалог заполнен. Откройте новый чат: прежние сообщения останутся в истории.',
      );
      return;
    }
    if (_thread.turns.isEmpty &&
        _store.summaries.length >= LocalChatStore.maxThreads) {
      setState(
        () => _problem =
            'История заполнена. В списке диалогов можно удалить ненужный.',
      );
      return;
    }
    final turn = ChatTurn(id: const Uuid().v4(), input: input);
    final stop = ChatStopToken();
    final history = _thread.turns;
    final hasOpenDraft = history.any(
      (t) =>
          t.draft != null && !t.saved && !t.discarded && _thread.isCurrent(t),
    );
    final priorReview = _savedResponse != null;
    final short = input.toLowerCase().trim().replaceFirst(
      RegExp(r'[.!]+$'),
      '',
    );
    final approveText =
        priorReview &&
        const {
          'да',
          'ок',
          'верно',
          'подтверждаю',
          'согласен',
          'согласна',
          'все верно',
          'всё верно',
          'да, верно',
          'сохрани',
          'подтверди',
        }.contains(short);
    final declineText =
        priorReview &&
        const {
          'нет',
          'отмена',
          'отмени',
          'не надо',
          'не делай',
        }.contains(short);
    _text.clear();
    _focus.unfocus();
    setState(() {
      _typed = false;
      _problem = null;
      _pending = turn.id;
      _stop = stop;
      _thread = _thread.append(turn);
      if (!approveText) _clearSavedAction();
    });
    unawaited(_record(_store.save(_thread)));
    unawaited(_record(_store.select(_thread.id)));
    _scrollToLatest();
    try {
      if (approveText || declineText) {
        _finish(
          turn.update(
            kind: ChatTurnKind.reply,
            readOnlyQuery: true,
            answer: approveText
                ? 'Для изменения сохранённой задачи нажмите «Подтвердить изменение» на её карточке. Текст не меняет задачи.'
                : 'Действие отменено. Задачи не изменены.',
          ),
        );
        return;
      }
      final model = widget.model;
      final now = widget.clock().toLocal();
      final shouldAnimate =
          model is KeeperLiteModel &&
          !MediaQuery.disableAnimationsOf(context) &&
          TickerMode.of(context);
      final started = Stopwatch()..start();
      final LocalReply reply;
      final query = await widget.queryTasks?.call(input, now);
      if (!mounted || stop.isCancelled || _pending != turn.id) return;
      if (query != null) {
        _finish(
          turn.update(
            kind: ChatTurnKind.reply,
            answer: query.text,
            readOnlyQuery: true,
          ),
        );
        return;
      }
      final saved = await widget.querySavedTasks?.call(
        input,
        now,
        hasOpenDraft,
      );
      if (!mounted || stop.isCancelled || _pending != turn.id) return;
      if (saved != null) {
        if (saved.candidates.isNotEmpty) {
          _savedResponse = saved;
          _savedTurnId = turn.id;
          _selectedSavedTask = saved.requiresSelection
              ? null
              : saved.candidates.single;
        }
        _finish(
          turn.update(
            kind: ChatTurnKind.reply,
            readOnlyQuery: true,
            answer: saved.candidates.isEmpty
                ? saved.text
                : '${saved.text}\nКарточка действует в текущем чате до следующей команды или закрытия приложения.',
          ),
        );
        return;
      }
      final batch = KeeperBatch.parse(input);
      if (batch != null) {
        if (model == null) {
          throw const FormatException(
            'Для нескольких задач установите Кипера.',
          );
        }
        if (history.length + 1 + batch.items.length > LocalChatStore.maxTurns) {
          throw const FormatException(
            'В этом диалоге недостаточно места для всех карточек. Откройте новый чат.',
          );
        }
        final replies = await batch.propose(
          model: model,
          localNow: now,
          stop: stop,
        );
        if (!mounted || stop.isCancelled || _pending != turn.id) return;
        final batchId = const Uuid().v4();
        final members = <ChatTurn>[];
        for (var i = 0; i < replies.length; i++) {
          final response = replies[i];
          final creationId = const Uuid().v4();
          final answer = await _withCoincidence(
            response?.text ?? '',
            response?.draft,
            now,
            creationId,
          );
          if (!mounted || stop.isCancelled || _pending != turn.id) return;
          members.add(
            ChatTurn(
              id: const Uuid().v4(),
              input: batch.items[i],
              kind: response == null ? ChatTurnKind.failed : ChatTurnKind.reply,
              answer: response == null
                  ? 'Не удалось подготовить эту карточку. Верните её во ввод и уточните отдельно.'
                  : answer,
              draft: response?.draft,
              batchId: batchId,
              batchIndex: i + 1,
              batchCount: replies.length,
              batchCreationId: creationId,
            ),
          );
        }
        _finishBatch(turn, batchId, members);
        return;
      }
      final pointer = KeeperBatch.target(input);
      if (pointer != null) {
        final id = _thread.latestBatchId;
        final target = id == null
            ? null
            : _thread.batchMember(id, pointer.index);
        if (target == null ||
            model == null ||
            target.draft?.keeper?.paused == true) {
          _finish(
            turn.update(
              kind: ChatTurnKind.reply,
              answer:
                  'Укажите актуальную открытую карточку последней группы или откройте нужную форму.',
              readOnlyQuery: true,
            ),
          );
          return;
        }
        final updated = await model.reply(
          history: [target],
          input: pointer.input,
          localNow: now,
          stop: stop,
        );
        if (!mounted || stop.isCancelled || _pending != turn.id) return;
        final prior = target.draft!.keeper!, next = updated.draft?.keeper;
        if (next == null ||
            next.id != prior.id ||
            next.revision <= prior.revision ||
            !_thread.isCurrent(target)) {
          _finish(
            turn.update(
              kind: ChatTurnKind.reply,
              answer:
                  'Уточнение не изменило выбранную карточку. Используйте её форму.',
              readOnlyQuery: true,
            ),
          );
          return;
        }
        final answer = await _withCoincidence(
          updated.text,
          updated.draft,
          now,
          target.batchCreationId,
        );
        if (!mounted ||
            stop.isCancelled ||
            _pending != turn.id ||
            !_thread.isCurrent(target)) {
          return;
        }
        _finish(
          ChatTurn(
            id: turn.id,
            input: input,
            kind: ChatTurnKind.reply,
            answer: answer,
            draft: updated.draft,
            batchId: target.batchId,
            batchIndex: target.batchIndex,
            batchCount: target.batchCount,
            batchCreationId: target.batchCreationId,
          ),
        );
        return;
      }
      if (KeeperBatch.looksTarget(input)) {
        _finish(
          turn.update(
            kind: ChatTurnKind.reply,
            answer:
                'Укажите номер карточки и текст: «Задача №2: перенеси на 15:00».',
            readOnlyQuery: true,
          ),
        );
        return;
      }
      final batchBoundary = _thread.requiresBatchTarget;
      if (batchBoundary && !KeeperBatch.explicitNewTask(input)) {
        _finish(
          turn.update(
            kind: ChatTurnKind.reply,
            answer:
                'Для уточнения укажите номер карточки, например «Задача №2: перенеси на 15:00». Для новой отдельной задачи начните с «Создай задачу».',
            readOnlyQuery: true,
          ),
        );
        return;
      }
      // A new explicit request after batch review must not use a sibling as
      // the implicit previous card. Read-only replies are context-neutral.
      final modelHistory = batchBoundary
          ? const <ChatTurn>[]
          : history.where((t) => !t.readOnlyQuery).toList();
      if (model is ProfileAwareLocalModel) {
        final data = (await widget.assistantHost.readProfile()).inferenceData;
        if (stop.isCancelled || !mounted) return;
        reply = await model.replyWithProfile(
          history: modelHistory,
          input: input,
          localNow: now,
          stop: stop,
          profileData: data,
        );
      } else if (model != null) {
        reply = await model.reply(
          history: modelHistory,
          input: input,
          localNow: now,
          stop: stop,
        );
      } else if (input.endsWith('?') ||
          {'привет', 'здравствуйте', 'помощь'}.contains(input.toLowerCase())) {
        reply = LocalReply(
          text:
              'Для беседы нужна локальная модель. Сейчас попробуйте запись по шаблону: «Завтра 09:30 — подготовить урок».',
        );
      } else {
        reply = LocalReply(
          draft: const TemplateDraftEngine().prepare(input, localNow: now),
        );
      }
      if (shouldAnimate && !stop.isCancelled && mounted) {
        final remaining = const Duration(milliseconds: 280) - started.elapsed;
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      }
      if (!mounted || stop.isCancelled || _pending != turn.id) return;
      final answer = await _withCoincidence(reply.text, reply.draft, now, null);
      if (!mounted || stop.isCancelled || _pending != turn.id) return;
      _finish(
        turn.update(
          kind: ChatTurnKind.reply,
          answer: answer,
          draft: reply.draft,
        ),
      );
    } on FormatException catch (e) {
      if (mounted && !stop.isCancelled && _pending == turn.id) {
        _finish(turn.update(kind: ChatTurnKind.failed, answer: e.message));
      }
    } catch (_) {
      if (mounted && !stop.isCancelled && _pending == turn.id) {
        _finish(
          turn.update(
            kind: ChatTurnKind.failed,
            answer:
                'Не удалось обработать запись. Её можно исправить и отправить снова.',
          ),
        );
      }
    }
  }

  Future<String> _withCoincidence(
    String answer,
    TaskSuggestion? draft,
    DateTime now,
    String? excludeId,
  ) async {
    final due = KeeperBatch.exactDue(draft);
    if (due == null || widget.coincidentCount == null) return answer;
    try {
      final count = await widget.coincidentCount!(due, now, excludeId);
      if (count > 0) {
        return '$answer\nНа момент подготовки на эту же дату и минуту уже запланировано задач: $count. Это совпадение времени, не проверка длительности.'
            .trim();
      }
      return answer;
    } catch (_) {
      return '$answer\nНе удалось проверить совпадения времени с текущим планом.'
          .trim();
    }
  }

  void _finishBatch(ChatTurn request, String batchId, List<ChatTurn> members) {
    final made = members.where((t) => t.draft != null).length;
    final summary = ChatTurn(
      id: request.id,
      input: request.input,
      kind: ChatTurnKind.reply,
      answer:
          'Подготовлено карточек: $made из ${members.length}. Сохраните каждую отдельно. Для правки напишите «Задача №2: ...» или откройте её форму.',
      batchId: batchId,
      batchCount: members.length,
    );
    setState(() {
      _thread = ChatThread(
        id: _thread.id,
        turns: [
          for (final t in _thread.turns)
            if (t.id == request.id) summary else t,
          ...members,
        ],
      );
      _pending = null;
      _stop = null;
    });
    unawaited(_record(_store.save(_thread)));
    _scrollToLatest();
  }

  int _batchCoincidences(ChatTurn turn) {
    final due = KeeperBatch.exactDue(turn.draft);
    if (due == null ||
        turn.batchId == null ||
        turn.saved ||
        turn.discarded ||
        !_thread.isCurrent(turn)) {
      return 0;
    }
    return _thread.turns
        .where(
          (t) =>
              t.id != turn.id &&
              t.batchId == turn.batchId &&
              t.batchIndex != turn.batchIndex &&
              !t.saved &&
              !t.discarded &&
              _thread.isCurrent(t) &&
              KeeperBatch.exactDue(t.draft) != null &&
              KeeperBatch.sameMinute(due, KeeperBatch.exactDue(t.draft)!),
        )
        .length;
  }

  void _finish(ChatTurn updated) {
    setState(() {
      _thread = _thread.replace(updated);
      _pending = null;
      _stop = null;
    });
    unawaited(_record(_store.save(_thread)));
    _scrollToLatest();
  }

  Future<void> _confirmSavedAction(
    ChatTurn turn,
    KeeperSavedResponse response,
    KeeperSavedCandidate chosen,
  ) async {
    final review = chosen.review;
    final apply = widget.applySavedTask;
    if (review == null ||
        apply == null ||
        _reviewing ||
        _voiceActive ||
        _pending != null ||
        _savedTurnId != turn.id ||
        !identical(_savedResponse, response) ||
        !identical(_selectedSavedTask, chosen)) {
      return;
    }
    final threadId = _thread.id;
    setState(() => _reviewing = true);
    bool isCurrent() =>
        mounted &&
        _reviewing &&
        _thread.id == threadId &&
        _pending == null &&
        _savedTurnId == turn.id &&
        identical(_savedResponse, response) &&
        identical(_selectedSavedTask, chosen);
    try {
      final success = await apply(review, isCurrent);
      if (!mounted || _thread.id != threadId) return;
      final answer = success
          ? 'Изменение сохранённой задачи применено: ${KeeperSavedActionCard.actionName(review.operation)}.'
          : 'Задача или срок изменились после просмотра. Повторите команду. Ничего не изменено этим действием.';
      setState(() {
        _clearSavedAction();
        _thread = _thread.replace(
          turn.update(
            kind: ChatTurnKind.reply,
            answer: answer,
            readOnlyQuery: true,
          ),
        );
      });
      await _record(_store.save(_thread));
    } catch (_) {
      if (mounted && _thread.id == threadId) {
        setState(() {
          _clearSavedAction();
          _problem =
              'Не удалось подтвердить результат. Проверьте задачу в плане перед повтором команды.';
        });
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Widget? _savedCard(ChatTurn turn) {
    final response = _savedResponse;
    if (response == null || _savedTurnId != turn.id) return null;
    final chosen = _selectedSavedTask;
    final enabled = !_reviewing && !_voiceActive && _pending == null;
    return KeeperSavedActionCard(
      response: response,
      selected: chosen,
      now: widget.clock(),
      onChoose: !enabled
          ? null
          : (candidate) {
              if (_savedTurnId != turn.id ||
                  !identical(_savedResponse, response) ||
                  _reviewing ||
                  _pending != null ||
                  !response.candidates.contains(candidate)) {
                return;
              }
              setState(() => _selectedSavedTask = candidate);
            },
      onCancel: !enabled
          ? null
          : () {
              if (_savedTurnId != turn.id ||
                  !identical(_savedResponse, response)) {
                return;
              }
              setState(() {
                _clearSavedAction();
                _thread = _thread.replace(
                  turn.update(
                    kind: ChatTurnKind.reply,
                    answer: 'Действие отменено. Задачи не изменены.',
                    readOnlyQuery: true,
                  ),
                );
              });
              unawaited(_record(_store.save(_thread)));
            },
      onApply: !enabled || chosen == null || chosen.review == null
          ? null
          : () => _confirmSavedAction(turn, response, chosen),
    );
  }

  Future<void> _changeDraft(ChatTurn turn, {required bool edit}) async {
    if (turn.saved ||
        _reviewing ||
        _voiceActive ||
        turn.draft == null ||
        _pending != null ||
        (turn.draft!.keeper != null &&
            (!_thread.isCurrent(turn) || turn.draft!.keeper!.paused))) {
      return;
    }
    final id = _thread.id;
    bool isCurrent() =>
        mounted &&
        _reviewing &&
        _thread.id == id &&
        _thread.isCurrent(turn) &&
        _pending == null;
    setState(() => _reviewing = true);
    try {
      final TaskSuggestion? draft;
      bool saved = false;
      final creationId = turn.batchCreationId;
      if (creationId != null) {
        final action = edit
            ? widget.onEditBatchKeeper
            : widget.onSaveBatchKeeper;
        if (action == null) return;
        draft = null;
        saved = await action(turn.draft!, isCurrent, creationId);
      } else if (edit &&
          turn.draft!.keeper != null &&
          widget.onEditKeeper != null) {
        draft = null;
        saved = await widget.onEditKeeper!(turn.draft!, isCurrent);
      } else if (edit) {
        draft = await editChatDraft(context, turn.draft!);
      } else {
        draft = null;
        saved = turn.draft!.keeper != null && widget.onSaveKeeper != null
            ? await widget.onSaveKeeper!(turn.draft!, isCurrent)
            : await widget.onReview(turn.draft!);
      }
      if (!isCurrent() || (draft == null && !saved)) return;
      setState(
        () => _thread = _thread.replace(
          turn.update(kind: ChatTurnKind.reply, draft: draft, saved: saved),
        ),
      );
      await _record(_store.save(_thread));
    } catch (_) {
      if (mounted) {
        setState(
          () => _problem =
              'Не удалось завершить действие. Черновик остался в чате.',
        );
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  // Legacy snapshots did not distinguish rejection from intentional pause.
  // Never unlock those automatically; this tap only restores editing and
  // creates a new revision. A separate save gesture is still required.
  void _resumeDraft(ChatTurn turn) {
    final d = turn.draft;
    if (d == null ||
        d.keeper?.paused != true ||
        turn.saved ||
        turn.discarded ||
        _reviewing ||
        _voiceActive ||
        _pending != null ||
        !_thread.isCurrent(turn)) {
      return;
    }
    final restored = TaskSuggestion(
      title: d.title,
      notes: d.notes,
      localDue: d.localDue,
      checklist: d.checklist,
      keeper: d.keeper!.next(),
    );
    setState(
      () => _thread = _thread.replace(
        turn.update(
          kind: ChatTurnKind.reply,
          draft: restored,
          answer:
              'Черновик снова доступен для редактирования. В план ничего не записано.',
        ),
      ),
    );
    unawaited(_record(_store.save(_thread)));
  }

  Future<bool> _confirmDelete(String title) async =>
      (await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Удалить диалог?'),
          content: Text(
            '«$title» исчезнет из истории на этом устройстве. Созданные задачи останутся в плане.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить'),
            ),
          ],
        ),
      )) ??
      false;

  Future<void> _history() async {
    if (_reviewing || _historyOpen) return;
    _historyOpen = true;
    try {
      await _showHistory();
    } finally {
      _historyOpen = false;
      if (mounted) _scheduleHandoff();
    }
  }

  Future<void> _showHistory() async {
    _visibilityRevision++;
    _voiceAutoThread = null;
    _cancelVoice();
    _focus.unfocus();
    final items = _store.summaries;
    final action = await showKeeperSheet<({String id, bool delete})>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .65,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text(
                'История диалогов',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Отправьте первую запись, и диалог появится здесь.',
                  ),
                ),
              for (final item in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  selected: item.id == _thread.id,
                  leading: const Icon(Icons.chat_bubble_outline_rounded),
                  title: Text(
                    item.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(ctx, (id: item.id, delete: false)),
                  trailing: IconButton(
                    tooltip: 'Удалить диалог',
                    onPressed: () =>
                        Navigator.pop(ctx, (id: item.id, delete: true)),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action.delete) {
      final title = items.firstWhere((t) => t.id == action.id).label;
      if (!await _confirmDelete(title) || !mounted) return;
      _protectedComposers.remove(action.id);
      if (action.id == _thread.id) _switch(ChatThread.empty());
      await _record(_store.delete(action.id));
    } else {
      if (action.id == _thread.id) return;
      try {
        final thread = _store.load(action.id);
        if (thread != null) {
          if (_protectedComposers.containsKey(thread.id)) _bookmarkComposer();
          _switch(thread);
        }
      } on FormatException catch (e) {
        setState(() => _problem = e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleHandoff();
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final generating = _pending != null;
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxHeight < 360;
          return QDoneRouteMasthead(
            padding: EdgeInsets.zero,
            header: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 6, 0),
                  child: Row(
                    children: [
                      const QDoneSidebarButton(),
                      Expanded(
                        child: Text(
                          'Локальный помощник',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: type.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.6,
                          ),
                        ),
                      ),
                      if (compact)
                        IconButton(
                          key: const ValueKey('assistant-model-settings'),
                          onPressed: widget.onOpenSettings == null
                              ? null
                              : () {
                                  _voiceAutoThread = null;
                                  _cancelVoice();
                                  widget.onOpenSettings!();
                                },
                          tooltip: 'Помощник и данные',
                          icon: const Icon(Icons.memory_rounded),
                        ),
                      IconButton(
                        key: const ValueKey('assistant-history'),
                        onPressed: _reviewing ? null : _history,
                        tooltip: 'История диалогов',
                        icon: const Icon(Icons.history_rounded),
                      ),
                      IconButton(
                        key: const ValueKey('assistant-new-chat'),
                        onPressed: _reviewing ? null : _newChat,
                        tooltip: 'Новый чат',
                        icon: const Icon(Icons.edit_square),
                      ),
                    ],
                  ),
                ),
                if (!compact)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 9),
                      child: TextButton.icon(
                        key: const ValueKey('assistant-model-settings'),
                        onPressed: widget.onOpenSettings == null
                            ? null
                            : () {
                                _voiceAutoThread = null;
                                _cancelVoice();
                                widget.onOpenSettings!();
                              },
                        icon: Icon(
                          Icons.memory_rounded,
                          size: 17,
                          color: t.subdued,
                        ),
                        label: Text(
                          widget.model?.displayName ??
                              (widget.availability == KeeperAvailability.invalid
                                  ? 'Комплект Кипера требует замены'
                                  : 'ИИ-модель не установлена'),
                          style: type.labelMedium?.copyWith(color: t.subdued),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: (context, top) {
              final chat = Column(
                children: [
                  Expanded(
                    child: _thread.turns.isEmpty
                        ? ChatWelcome(
                            topInset: top,
                            onSample: _useText,
                            hasModel: widget.model != null,
                          )
                        : ListView.builder(
                            key: ValueKey(_thread.id),
                            controller: _scroll,
                            reverse: true,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: EdgeInsets.fromLTRB(16, top + 10, 16, 4),
                            itemCount: _thread.turns.length,
                            itemBuilder: (context, index) {
                              final turn = _thread
                                  .turns[_thread.turns.length - 1 - index];
                              final enabled =
                                  !_reviewing &&
                                  !generating &&
                                  !_voiceActive &&
                                  (turn.draft?.keeper == null ||
                                      _thread.isCurrent(turn));
                              return ChatTurnTile(
                                key: ValueKey(turn.id),
                                turn: turn,
                                savedActionCard: _savedCard(turn),
                                motionStyle: widget.motionStyle,
                                defaultReminderMinutes:
                                    widget.defaultReminderMinutes,
                                now: widget.clock(),
                                latest: index == 0,
                                current: _thread.isCurrent(turn),
                                batchCoincidences: _batchCoincidences(turn),
                                onDiscard:
                                    turn.draft?.keeper == null ||
                                        !enabled ||
                                        turn.saved
                                    ? null
                                    : () {
                                        if (!_thread.isCurrent(turn) ||
                                            _reviewing ||
                                            _voiceActive ||
                                            _pending != null) {
                                          return;
                                        }
                                        setState(
                                          () => _thread = _thread.replace(
                                            turn.update(
                                              kind: ChatTurnKind.reply,
                                              discarded: true,
                                            ),
                                          ),
                                        );
                                        unawaited(
                                          _record(_store.save(_thread)),
                                        );
                                      },
                                onResume:
                                    enabled &&
                                        turn.draft?.keeper?.paused == true
                                    ? () => _resumeDraft(turn)
                                    : null,
                                onEdit:
                                    !enabled ||
                                        turn.draft?.keeper?.paused == true
                                    ? null
                                    : () => _changeDraft(turn, edit: true),
                                onReview:
                                    !enabled ||
                                        turn.draft?.keeper?.paused == true
                                    ? null
                                    : () => _changeDraft(turn, edit: false),
                                onRestore: !enabled || _typed
                                    ? null
                                    : () => _useText(
                                        turn.batchIndex != null &&
                                                turn.kind == ChatTurnKind.failed
                                            ? KeeperBatch.inferenceText(
                                                turn.input,
                                              )
                                            : turn.input,
                                      ),
                              );
                            },
                          ),
                  ),
                  if (_protectedComposers.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey('assistant-widget-return-draft'),
                        onPressed: _pendingOrEditing
                            ? null
                            : _returnProtectedComposer,
                        icon: const Icon(Icons.replay_rounded, size: 17),
                        label: Text(
                          _protectedComposers.length == 1
                              ? 'Вернуть прежний ввод'
                              : 'Вернуть прежний ввод (${_protectedComposers.length})',
                        ),
                      ),
                    ),
                  if (_queuedHandoff != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey('assistant-widget-cancel-handoff'),
                        onPressed: () {
                          setState(() {
                            _queuedHandoff = null;
                            _problem = null;
                          });
                          _scheduleHandoff();
                        },
                        icon: const Icon(Icons.close, size: 17),
                        label: const Text(
                          'Отменить ожидающую голосовую запись',
                        ),
                      ),
                    ),
                  if (_problem != null)
                    Material(
                      color: t.mutedSurface,
                      child: ListTile(
                        dense: true,
                        title: Semantics(
                          liveRegion: true,
                          child: Text(_problem!),
                        ),
                        trailing: IconButton(
                          tooltip: 'Скрыть сообщение',
                          onPressed: () => setState(() => _problem = null),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Material(
                      color: t.elevatedSurface,
                      shape: QDoneShape.of(
                        context,
                        radius: 25,
                        cut: 24,
                        side: BorderSide(color: t.line),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: QDoneMastheadScrollExclusion(
                                child: TextField(
                                  key: const ValueKey('assistant-note'),
                                  controller: _text,
                                  focusNode: _focus,
                                  readOnly: generating || _voiceActive,
                                  minLines: 1,
                                  maxLines: compact ? 1 : 3,
                                  maxLength: TaskSuggestion.maxInputLength,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  style: type.bodyMedium,
                                  onChanged: (s) {
                                    _visibilityRevision++;
                                    _voiceAutoThread = null;
                                    final typed = s.trim().isNotEmpty;
                                    if (typed != _typed) {
                                      setState(() => _typed = typed);
                                    }
                                  },
                                  decoration: const InputDecoration(
                                    hintText: 'Запишите задачу…',
                                    counterText: '',
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: EdgeInsets.symmetric(
                                      vertical: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (_voiceAvailable)
                              SizedBox.square(
                                dimension: 48,
                                child: IconButton(
                                  key: const ValueKey('assistant-mic'),
                                  tooltip: _voiceActive
                                      ? 'Завершить запись'
                                      : 'Голосовой ввод',
                                  color: _voiceActive
                                      ? AppColors.primaryFor(context)
                                      : t.foreground,
                                  onPressed: _voiceActive
                                      ? (_voicePhase ==
                                                KeeperVoicePanelPhase.recording
                                            ? _finishVoice
                                            : null)
                                      : (_reviewing ||
                                                generating ||
                                                !_voiceVisible
                                            ? null
                                            : () => _startVoice()),
                                  icon: Icon(
                                    _voiceActive
                                        ? Icons.stop_circle_outlined
                                        : Icons.mic_none_rounded,
                                  ),
                                ),
                              ),
                            ChatSendArrow(
                              key: const ValueKey('assistant-send'),
                              stopping: generating,
                              onPressed: generating
                                  ? _cancel
                                  : (_typed && !_reviewing && !_voiceActive
                                        ? _send
                                        : null),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: _voiceActive,
                    child: TickerMode(
                      enabled: !_voiceActive,
                      child: ExcludeFocus(excluding: _voiceActive, child: chat),
                    ),
                  ),
                  if (_voiceActive)
                    // The pinned masthead's glass extends 36 logical pixels
                    // below its measured header (opaque in high contrast).
                    // Outer SafeArea already reserves the shell dock, including
                    // the floating glass navigation.
                    LayoutBuilder(
                      builder: (context, viewport) {
                        final reservedTop = (top + 36)
                            .clamp(0.0, viewport.maxHeight)
                            .toDouble();
                        return Padding(
                          padding: EdgeInsets.fromLTRB(16, reservedTop, 16, 0),
                          child: QDoneMastheadScrollExclusion(
                            child: KeeperVoiceSpectrumPanel(
                              spectrum: _voiceSpectrum,
                              transcript: _voiceCommitted,
                              partial: _voicePartial,
                              phase: _voicePhase,
                              onFinish: _finishVoice,
                              onCancel: _cancelVoice,
                              elapsed: _voiceClock.elapsed,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
