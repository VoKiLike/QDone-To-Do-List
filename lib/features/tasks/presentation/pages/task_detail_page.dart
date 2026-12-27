import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_surface.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/task_completion_trend.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:qdone/features/tasks/presentation/utils/task_visual_tokens.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_checklist.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_completion_history.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';

class TaskDetailPage extends ConsumerStatefulWidget {
  const TaskDetailPage({super.key, required this.taskId});

  final String taskId;

  @override
  ConsumerState<TaskDetailPage> createState() => _TaskDetailPageState();
}

enum _TaskAction { complete, restore, snooze, tomorrow }

class _TaskDetailPageState extends ConsumerState<TaskDetailPage> {
  bool _busy = false;

  Future<void> _act(Task task, _TaskAction action) async {
    if (_busy) return;
    final controller = ref.read(tasksControllerProvider.notifier);
    setState(() => _busy = true);
    unawaited(TaskHaptics.tap().catchError((Object _) {}));
    try {
      switch (action) {
        case _TaskAction.complete:
          await controller.complete(task);
        case _TaskAction.restore:
          await controller.restore(task);
        case _TaskAction.snooze:
          await controller.snooze(task, const Duration(minutes: 15));
        case _TaskAction.tomorrow:
          final now = DateTime.now();
          await controller.reschedule(
            task,
            DateTime(now.year, now.month, now.day + 1, 9),
          );
      }
      if (!mounted) return;
      if (ref.read(tasksControllerProvider).hasError) {
        _showUpdateError(task.id);
        return;
      }
      if (action == _TaskAction.complete || action == _TaskAction.restore) {
        _leaveTask(context);
      } else {
        ref.invalidate(taskByIdProvider(task.id));
      }
    } catch (_) {
      if (mounted) _showUpdateError(task.id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showUpdateError(String taskId) {
    ref.invalidate(taskByIdProvider(taskId));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Не удалось подтвердить изменение. Проверьте задачу и напоминания.',
        ),
      ),
    );
  }

  Future<void> _move(Task task) async {
    if (_busy) return;
    final action = await showModalBottomSheet<_TaskAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.elevatedSurface(context),
      shape: QDoneShape.isAngular(context) ? null : QDoneShape.of(context),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Перенести задачу',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('Через 15 минут'),
                subtitle: const Text(
                  'Перенести срок и поставить новое напоминание',
                ),
                onTap: () => Navigator.pop(context, _TaskAction.snooze),
              ),
              ListTile(
                leading: const Icon(Icons.wb_sunny_outlined),
                title: const Text('Завтра в 09:00'),
                subtitle: const Text(
                  'Перенести срок вместе с текущими напоминаниями',
                ),
                onTap: () => Navigator.pop(context, _TaskAction.tomorrow),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && action != null) {
      final latest = ref.read(taskByIdProvider(task.id)).valueOrNull;
      if (latest != null && !latest.isCompleted && !latest.isArchived) {
        await _act(latest, action);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = taskByIdProvider(widget.taskId);
    final state = ref.watch(provider);
    final task = state.valueOrNull;
    final now = DateTime.now();
    final status = task == null ? null : TaskVisualTokens.statusOf(task, now);
    final finished =
        status == TaskStatus.completed || status == TaskStatus.archived;
    final tokens = AppColors.tokens(context);
    final size = MediaQuery.sizeOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 26;
    final inlineActions = size.height < 330 || (size.height < 470 && largeText);
    final actions = task == null
        ? null
        : _TaskActions(
            busy: _busy,
            finished: finished,
            primaryLabel: switch (status) {
              TaskStatus.archived => 'Вернуть из архива',
              TaskStatus.completed => 'Вернуть в активные',
              _ => 'Готово',
            },
            onPrimary: () => _act(
              task,
              finished ? _TaskAction.restore : _TaskAction.complete,
            ),
            onMove: () => _move(task),
          );
    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: tokens.canvas,
        foregroundColor: tokens.foreground,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: BackButton(onPressed: () => _leaveTask(context)),
        title: Text(
          'Задача',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: tokens.subdued,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (task != null && !finished)
            IconButton(
              tooltip: 'Редактировать задачу',
              onPressed: _busy
                  ? null
                  : () => TaskFormModal.show(context, ref, task: task),
              icon: const Icon(Icons.edit_outlined, size: 21),
            )
          else
            const SizedBox(width: 48),
          const SizedBox(width: 6),
        ],
      ),
      body: LiquidBackground(
        child: state.when(
          skipLoadingOnReload: true,
          loading: () => const _DetailMessage(message: 'Загрузка задачи…'),
          error: (_, _) => _DetailMessage(
            message: 'Не удалось открыть задачу',
            action: TextButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text('Повторить'),
            ),
          ),
          data: (current) => current == null
              ? const _DetailMessage(message: 'Задача не найдена')
              : SafeArea(
                  bottom: inlineActions,
                  child: ListView(
                    key: PageStorageKey('task-detail-${current.id}'),
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                    children: [
                      _DetailWidth(
                        child: _TaskContent(
                          task: current,
                          status: status!,
                          now: now,
                          note: _storedStep(current),
                          onEdit: finished || _busy
                              ? null
                              : () => TaskFormModal.show(
                                  context,
                                  ref,
                                  task: current,
                                ),
                          onSubtaskChange: finished || _busy
                              ? null
                              : (id, done) => ref
                                    .read(tasksControllerProvider.notifier)
                                    .setSubtaskDone(current, id, done),
                        ),
                      ),
                      if (inlineActions && actions != null) ...[
                        const SizedBox(height: 12),
                        actions,
                      ],
                    ],
                  ),
                ),
        ),
      ),
      bottomNavigationBar: inlineActions ? null : actions,
    );
  }

  String? _storedStep(Task task) {
    // Older v2 builds kept this locally, separate from the task. Remove the
    // old flow without removing text someone may already have written.
    final key =
        'qdone.focus.next-step.v1.'
        '${Uri.encodeComponent(task.id)}.${task.createdAt.millisecondsSinceEpoch}';
    final value = ref.read(sharedPreferencesProvider).get(key);
    return value is String && value.trim().isNotEmpty ? value : null;
  }
}

class _TaskContent extends StatelessWidget {
  const _TaskContent({
    required this.task,
    required this.status,
    required this.now,
    required this.note,
    required this.onSubtaskChange,
    required this.onEdit,
  });

  final Task task;
  final TaskStatus status;
  final DateTime now;
  final String? note;
  final VoidCallback? onEdit;
  final Future<void> Function(String id, bool done)? onSubtaskChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColors.tokens(context);
    final description = task.description?.trim();
    final cadence = CompletionCadence.forRule(task.recurrenceRule);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            task.title,
            key: const ValueKey('task-detail-title'),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontSize: 32,
              height: 1.15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.75,
              color: tokens.foreground,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _MetaPill(
              icon: Icons.schedule_rounded,
              label: _dueLabel(task.dueDateTime, now),
              spokenLabel: 'Срок: ${_dateTimeLabel(task.dueDateTime)}',
              color: tokens.subdued,
            ),
            _MetaPill(
              icon:
                  TaskVisualTokens.statusIcon(status) ??
                  Icons.radio_button_checked_rounded,
              label: status.label,
              color: TaskVisualTokens.colorForStatusIn(context, status),
              tinted: true,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (task.subtasks.isNotEmpty) ...[
          _DetailSurface(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 3, 13, 3),
              child: TaskChecklistShelf(
                key: ValueKey(task.id),
                items: task.subtasks,
                standalone: true,
                onChange: onSubtaskChange,
              ),
            ),
          ),
          const SizedBox(height: 13),
        ],
        if (cadence != null) ...[
          _DetailSurface(
            child: TaskCompletionHistory(taskId: task.id, cadence: cadence),
          ),
          const SizedBox(height: 13),
        ],
        if (description != null && description.isNotEmpty) ...[
          _DetailSurface(
            child: _DetailText(label: 'Описание', text: description),
          ),
          const SizedBox(height: 13),
        ],
        _DetailSurface(child: _TaskSchedule(task: task)),
        const SizedBox(height: 13),
        if (onEdit != null &&
            task.subtasks.isEmpty &&
            (description == null || description.isEmpty)) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.playlist_add),
              label: const Text('Добавить описание или шаги'),
            ),
          ),
          const SizedBox(height: 6),
        ],
        _DetailSurface(
          child: _TaskDetails(key: ValueKey(task.id), task: task, note: note),
        ),
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.color,
    this.spokenLabel,
    this.tinted = false,
  });

  final IconData icon;
  final String label;
  final String? spokenLabel;
  final Color color;
  final bool tinted;

  @override
  Widget build(BuildContext context) => Semantics(
    label: spokenLabel ?? label,
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: QDoneShape.surface(
        context,
        BoxDecoration(
          color: tinted
              ? color.withValues(alpha: 0.11)
              : AppColors.surface(context),
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(9),
            bottomLeft: Radius.circular(4),
          ),
        ),
        radius: 10,
        cut: 10,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DetailSurface extends StatelessWidget {
  const _DetailSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.surface,
        shape: QDoneShape.adapt(
          context,
          monochrome: taskControlShape.copyWith(
            side: BorderSide(color: tokens.line.withValues(alpha: .72)),
          ),
          radius: 18,
          cut: 21,
        ),
      ),
      child: child,
    );
  }
}

/// A schedule, not a notification log. This avoids implying Android delivered
/// an alarm when the database only records the requested time.
class _TaskSchedule extends StatelessWidget {
  const _TaskSchedule({required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final text = Theme.of(context).textTheme;
    final enabled = task.reminders.where((r) => r.isEnabled).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    final entries = <(IconData, String, String)>[
      (Icons.event_outlined, 'Срок', _dateTimeLabel(task.dueDateTime)),
      (
        Icons.notifications_none_rounded,
        'Сигналы по плану',
        enabled.isEmpty
            ? 'Не назначены'
            : enabled.map((r) => _dateTimeLabel(r.dateTime)).join('  ·  '),
      ),
      if (task.recurrenceRule.isEnabled)
        (Icons.repeat_rounded, 'Ритм задачи', task.recurrenceRule.summary),
      if (task.completedAt != null)
        (
          Icons.done_rounded,
          'Отметка выполнения',
          _dateTimeLabel(task.completedAt!),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Расписание задачи',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          for (final (i, entry) in entries.indexed)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == entries.length - 1 ? 0 : 12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: t.mutedSurface,
                      shape: QDoneShape.adapt(
                        context,
                        monochrome: taskControlShape,
                        radius: 8,
                        cut: 10,
                      ),
                    ),
                    child: Icon(entry.$1, size: 17, color: t.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.$2,
                          style: text.bodySmall?.copyWith(color: t.subdued),
                        ),
                        Text(
                          entry.$3,
                          style: text.bodyMedium?.copyWith(color: t.foreground),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DetailWidth extends StatelessWidget {
  const _DetailWidth({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );
}

class _DetailText extends StatelessWidget {
  const _DetailText({
    required this.label,
    required this.text,
    this.selectable = false,
  });
  final String label;
  final String text;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final base = styles.bodyMedium?.copyWith(
      height: 1.48,
      color: AppColors.foreground(context),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              label,
              style: styles.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 7),
          if (selectable)
            SelectableText(text, style: base)
          else
            Text(text, style: base),
        ],
      ),
    );
  }
}

class _TaskDetails extends StatefulWidget {
  const _TaskDetails({super.key, required this.task, required this.note});

  final Task task;
  final String? note;

  @override
  State<_TaskDetails> createState() => _TaskDetailsState();
}

class _TaskDetailsState extends State<_TaskDetails> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final tokens = AppColors.tokens(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: QDoneShape.adapt(
                context,
                monochrome: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 10,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 34),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: tokens.subdued,
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text('Подробности', style: text.titleSmall),
                      ),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: tokens.subdued,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_expanded) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in [
                  ('Категория', task.category.name),
                  ('Приоритет', task.priority.label),
                  ('Энергия', task.energyLevel.label),
                  ('Повтор', task.recurrenceRule.summary),
                  ('Напоминания', _reminderSummary(task)),
                  ('Создана', _dateTimeLabel(task.createdAt)),
                  if (task.completedAt != null)
                    ('Последняя отметка', _dateTimeLabel(task.completedAt!)),
                ])
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: text.bodySmall?.copyWith(
                            color: tokens.subdued,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(value, style: text.bodyMedium),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (widget.note != null) ...[
            Divider(height: 1, color: tokens.line),
            _DetailText(
              label: 'Сохранённая заметка',
              text: widget.note!,
              selectable: true,
            ),
          ],
        ],
      ],
    );
  }
}

class _TaskActions extends StatelessWidget {
  const _TaskActions({
    required this.busy,
    required this.finished,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onMove,
  });

  final bool busy;
  final bool finished;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final shape = QDoneShape.adapt(
      context,
      monochrome: taskControlShape,
      radius: 17,
      cut: 20,
    );
    final outline = OutlinedButton.styleFrom(
      foregroundColor: tokens.foreground,
      side: BorderSide(color: tokens.line),
      minimumSize: const Size(54, 51),
      shape: shape,
    ).copyWith(animationDuration: reducedMotion ? Duration.zero : null);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.canvas,
        border: Border(
          top: BorderSide(color: tokens.line.withValues(alpha: 0.55)),
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(18, 10, 18, 12),
        child: _DetailWidth(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showMoveLabel =
                  constraints.maxWidth >= 330 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 19;
              return Row(
                children: [
                  if (!finished) ...[
                    if (showMoveLabel)
                      OutlinedButton.icon(
                        onPressed: busy ? null : onMove,
                        style: outline,
                        icon: const Icon(Icons.more_time_rounded, size: 20),
                        label: const Text('Перенести'),
                      )
                    else
                      Tooltip(
                        message: 'Перенести',
                        child: OutlinedButton(
                          onPressed: busy ? null : onMove,
                          style: outline.copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.all(12),
                            ),
                          ),
                          child: const Icon(Icons.more_time_rounded, size: 20),
                        ),
                      ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy ? null : onPrimary,
                      icon: Icon(
                        busy
                            ? Icons.more_horiz_rounded
                            : finished
                            ? Icons.restore_rounded
                            : Icons.done_rounded,
                        size: 21,
                        semanticLabel: busy ? 'Сохраняем' : null,
                      ),
                      label: Text(primaryLabel, textAlign: TextAlign.center),
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.primary,
                        foregroundColor: tokens.isLight
                            ? tokens.accentForeground
                            : tokens.canvas,
                        disabledBackgroundColor: tokens.mutedSurface,
                        disabledForegroundColor: tokens.subdued,
                        minimumSize: const Size(48, 51),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 9,
                        ),
                        shape: shape,
                        animationDuration: reducedMotion ? Duration.zero : null,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DetailMessage extends StatelessWidget {
  const _DetailMessage({required this.message, this.action});
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (action != null) action!,
        ],
      ),
    ),
  );
}

void _leaveTask(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/tasks');
  }
}

String _dueLabel(DateTime due, DateTime now) {
  final clock = DateFormat('HH:mm').format(due);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  if (DateUtils.isSameDay(due, now)) return 'Сегодня, $clock';
  if (DateUtils.isSameDay(due, tomorrow)) return 'Завтра, $clock';
  final format = DateFormat(due.year == now.year ? 'dd.MM' : 'dd.MM.yyyy');
  return '${format.format(due)}, $clock';
}

String _reminderSummary(Task task) {
  final times = [
    for (final reminder in task.reminders)
      if (reminder.isEnabled) reminder.dateTime,
  ]..sort();
  if (times.isEmpty) return 'Нет активных';
  return times.map(_dateTimeLabel).join('\n');
}

String _dateTimeLabel(DateTime time) =>
    DateFormat('dd.MM.yyyy · HH:mm').format(time.toLocal());
