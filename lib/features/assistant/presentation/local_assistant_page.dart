import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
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
import 'package:qdone/features/assistant/presentation/assistant_personalization.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/chat_surfaces.dart';
import 'package:qdone/features/assistant/presentation/edit_chat_draft.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:uuid/uuid.dart';

/// Null means no weights or runtime, not a secretly hosted model.
final _keeperStatus = FutureProvider.autoDispose<KeeperAvailability>((ref) {
  const bridge = KeeperBridge();
  ref.onDispose(() => unawaited(bridge.release()));
  return bridge.status();
});
final localChatModelProvider = Provider.autoDispose<LocalConversationModel?>(
  (ref) => ref.watch(_keeperStatus).valueOrNull == KeeperAvailability.ready
      ? const KeeperLiteModel(KeeperBridge())
      : null,
);
final localChatStoreProvider = Provider<LocalChatStore>(
  (ref) => LocalChatStore(ref.watch(sharedPreferencesProvider)),
);

/// A drawer action works whether the chat branch is already mounted or not.
final assistantNewChatSignalProvider = StateProvider<int>((_) => 0);

class LocalAssistantPage extends ConsumerWidget {
  const LocalAssistantPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AssistantWorkspace(
      model: ref.watch(localChatModelProvider),
      availability: ref.watch(_keeperStatus).valueOrNull,
      manage: (remove) async {
        const bridge = KeeperBridge();
        try {
          return await (remove ? bridge.remove() : bridge.install());
        } finally {
          if (context.mounted) ref.invalidate(_keeperStatus);
        }
      },
      store: ref.watch(localChatStoreProvider),
      newChatRequest: ref.watch(assistantNewChatSignalProvider),
      onConsumed: (id) {
        final signal = ref.read(assistantNewChatSignalProvider.notifier);
        if (signal.state == id) signal.state = 0;
      },
      onReview: (draft) async {
        var saved = false;
        final due = draft.localDue;
        final fields = draft.keeper;
        final reviewed = fields == null
            ? null
            : await reviewKeeper(context, fields);
        if (!context.mounted || (fields != null && reviewed == null)) {
          return false;
        }
        final name = reviewed?.category;
        final category = name == null
            ? null
            : TaskFormCategories.presets
                      .where((c) => c.name == name)
                      .firstOrNull ??
                  TaskCategory(
                    id: 'custom',
                    name: name,
                    colorValue: TaskFormCategories.personal.colorValue,
                  );
        await TaskFormModal.show(
          context,
          ref,
          initialTitle: draft.title,
          initialDescription: draft.notes,
          initialPriority: reviewed?.priority,
          initialCategory: category,
          initialRepeat: reviewed?.repeat,
          initialReminderMinutes: reviewed?.minutes,
          initialDate: reviewed?.date ?? due,
          initialTime:
              reviewed?.time ??
              (due == null ? null : TimeOfDay.fromDateTime(due)),
          initialSubtasks: [
            for (final s in draft.checklist)
              TaskSubtask(id: const Uuid().v4(), title: s),
          ],
          onSaved: () => saved = true,
        );
        return saved;
      },
    );
  }
}

class AssistantWorkspace extends StatefulWidget {
  const AssistantWorkspace({
    super.key,
    this.model,
    this.availability,
    this.manage,
    this.assistantHost = const AndroidAssistantHost(),
    this.store,
    this.newChatRequest = 0,
    this.onConsumed,
    required this.onReview,
    this.clock = DateTime.now,
  });
  final LocalConversationModel? model;
  final KeeperAvailability? availability;
  final Future<bool> Function(bool remove)? manage;
  final AssistantHost assistantHost;
  final LocalChatStore? store;
  final int newChatRequest;
  final ValueChanged<int>? onConsumed;
  final Future<bool> Function(TaskSuggestion draft) onReview;
  final DateTime Function() clock;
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      _thread = _store.load(_store.active) ?? ChatThread.empty();
    } on FormatException catch (e) {
      _thread = ChatThread.empty();
      _problem = e.message;
    }
    _consume();
  }

  @override
  void didUpdateWidget(AssistantWorkspace old) {
    super.didUpdateWidget(old);
    if (old.newChatRequest != widget.newChatRequest) _consume();
  }

  void _consume() {
    final n = widget.newChatRequest;
    if (n == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.newChatRequest != n) return;
      _newChat();
      widget.onConsumed?.call(n);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    if (state == AppLifecycleState.paused && widget.model is KeeperLiteModel) {
      _cancel();
      unawaited(const KeeperBridge().release());
    }
  }

  void _switch(ChatThread thread) {
    _cancel();
    _text.clear();
    _focus.unfocus();
    setState(() {
      _thread = thread;
      _typed = false;
      _problem = null;
    });
    unawaited(_record(_store.select(thread.turns.isEmpty ? null : thread.id)));
    _scrollToLatest();
  }

  void _newChat() {
    if (_reviewing) return;
    _switch(ChatThread.empty());
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _useText(String text) {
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
    if (_pending != null || _reviewing) return;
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
    _text.clear();
    _focus.unfocus();
    setState(() {
      _typed = false;
      _problem = null;
      _pending = turn.id;
      _stop = stop;
      _thread = _thread.append(turn);
    });
    unawaited(_record(_store.save(_thread)));
    unawaited(_record(_store.select(_thread.id)));
    _scrollToLatest();
    try {
      final model = widget.model;
      final now = widget.clock().toLocal();
      final LocalReply reply;
      if (model is ProfileAwareLocalModel) {
        final data = (await widget.assistantHost.readProfile()).inferenceData;
        if (stop.isCancelled || !mounted) return;
        reply = await model.replyWithProfile(
          history: history,
          input: input,
          localNow: now,
          stop: stop,
          profileData: data,
        );
      } else if (model != null) {
        reply = await model.reply(
          history: history,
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
      if (!mounted || stop.isCancelled || _pending != turn.id) return;
      _finish(
        turn.update(
          kind: ChatTurnKind.reply,
          answer: reply.text,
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

  void _finish(ChatTurn updated) {
    setState(() {
      _thread = _thread.replace(updated);
      _pending = null;
      _stop = null;
    });
    unawaited(_record(_store.save(_thread)));
    _scrollToLatest();
  }

  Future<void> _changeDraft(ChatTurn turn, {required bool edit}) async {
    if (turn.saved ||
        _reviewing ||
        turn.draft == null ||
        _pending != null ||
        (turn.draft!.keeper != null &&
            (!_thread.isCurrent(turn) || turn.draft!.keeper!.locked))) {
      return;
    }
    final id = _thread.id;
    setState(() => _reviewing = true);
    try {
      final TaskSuggestion? draft;
      bool saved = false;
      if (edit) {
        draft = await editChatDraft(context, turn.draft!);
      } else {
        draft = null;
        saved = await widget.onReview(turn.draft!);
      }
      if (!mounted || id != _thread.id || (draft == null && !saved)) return;
      setState(
        () => _thread = _thread.replace(
          turn.update(kind: ChatTurnKind.reply, draft: draft, saved: saved),
        ),
      );
      await _record(_store.save(_thread));
    } catch (_) {
      if (mounted) {
        setState(
          () => _problem = 'Не удалось открыть форму. Черновик остался в чате.',
        );
      }
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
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
    if (_reviewing) return;
    _focus.unfocus();
    final items = _store.summaries;
    final action = await showModalBottomSheet<({String id, bool delete})>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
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
      if (action.id == _thread.id) _switch(ChatThread.empty());
      await _record(_store.delete(action.id));
    } else {
      if (action.id == _thread.id) return;
      try {
        final thread = _store.load(action.id);
        if (thread != null) _switch(thread);
      } on FormatException catch (e) {
        setState(() => _problem = e.message);
      }
    }
  }

  Future<void> _manageModel(bool remove) async {
    if (remove) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Удалить Кипер Lite?'),
          content: const Text('Удалятся только файлы модели.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Назад'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    try {
      final ok = await widget.manage!(remove);
      if (mounted && ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              remove ? 'Модель удалена.' : 'Кипер Lite установлен и проверен.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _problem =
              'Не удалось изменить установку. Проверьте комплект .qkeeper версии 0.9.',
        );
      }
    }
  }

  Future<void> _settings() async {
    _focus.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .78,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
              children: [
                Text(
                  'Помощник и данные',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.memory_rounded),
                  title: Text(
                    widget.model?.displayName ?? 'ИИ-модель не установлена',
                  ),
                  subtitle: Text(
                    widget.model == null
                        ? (widget.availability == KeeperAvailability.absent
                              ? 'Доступен ручной ввод. Можно установить закрытый комплект Кипера Lite с телефона.'
                              : widget.availability ==
                                    KeeperAvailability.invalid
                              ? 'Комплект не открылся. Замените или удалите его; ручной ввод доступен.'
                              : 'Доступна запись по шаблону. Для Кипера нужна закрытая сборка с локальным движком.')
                        : 'Модель работает на этом устройстве.',
                  ),
                ),
                if (widget.manage != null &&
                    {
                      KeeperAvailability.ready,
                      KeeperAvailability.absent,
                      KeeperAvailability.invalid,
                    }.contains(widget.availability)) ...[
                  if (widget.availability != KeeperAvailability.ready)
                    ListTile(
                      leading: const Icon(Icons.file_open_outlined),
                      title: const Text('Установить Кипер Lite из файла'),
                      subtitle: const Text(
                        'Только закрытый пакет .qkeeper версии 0.9. Интернет не нужен.',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(_manageModel(false));
                      },
                    ),
                  if (widget.availability != KeeperAvailability.absent)
                    ListTile(
                      leading: const Icon(Icons.delete_outline),
                      title: const Text('Удалить модель с устройства'),
                      subtitle: const Text(
                        'Задачи и история чатов сохранятся.',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(_manageModel(true));
                      },
                    ),
                ],
                AssistantPersonalizationPanel(host: widget.assistantHost),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.lock_outline_rounded),
                  title: Text('Локальная история'),
                  subtitle: Text(
                    'QDone не отправляет переписку на сервер. Удалить диалог можно из истории.',
                  ),
                ),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.fact_check_outlined),
                  title: Text('Добавление в план'),
                  subtitle: Text(
                    'Помощник предлагает черновики. Чтобы создать задачу, проверьте поля и подтвердите сохранение в форме.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                          onPressed: _settings,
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
                        onPressed: _settings,
                        icon: Icon(
                          Icons.memory_rounded,
                          size: 17,
                          color: t.subdued,
                        ),
                        label: Text(
                          widget.model?.displayName ??
                              'ИИ-модель не установлена',
                          style: type.labelMedium?.copyWith(color: t.subdued),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: (context, top) => Column(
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
                            final turn =
                                _thread.turns[_thread.turns.length - 1 - index];
                            final enabled =
                                !_reviewing &&
                                !generating &&
                                (turn.draft?.keeper == null ||
                                    _thread.isCurrent(turn));
                            return ChatTurnTile(
                              key: ValueKey(turn.id),
                              turn: turn,
                              latest: index == 0,
                              current: _thread.isCurrent(turn),
                              onDiscard:
                                  turn.draft?.keeper == null ||
                                      !enabled ||
                                      turn.saved
                                  ? null
                                  : () {
                                      if (!_thread.isCurrent(turn) ||
                                          _reviewing ||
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
                                      unawaited(_record(_store.save(_thread)));
                                    },
                              onEdit:
                                  !enabled || turn.draft?.keeper?.locked == true
                                  ? null
                                  : () => _changeDraft(turn, edit: true),
                              onReview:
                                  !enabled || turn.draft?.keeper?.locked == true
                                  ? null
                                  : () => _changeDraft(turn, edit: false),
                              onRestore: !enabled || _typed
                                  ? null
                                  : () => _useText(turn.input),
                            );
                          },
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
                            child: TextField(
                              key: const ValueKey('assistant-note'),
                              controller: _text,
                              focusNode: _focus,
                              readOnly: generating,
                              minLines: 1,
                              maxLines: compact ? 1 : 3,
                              maxLength: TaskSuggestion.maxInputLength,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              style: type.bodyMedium,
                              onChanged: (s) {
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
                          ChatSendArrow(
                            key: const ValueKey('assistant-send'),
                            stopping: generating,
                            onPressed: generating
                                ? _cancel
                                : (_typed && !_reviewing ? _send : null),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
