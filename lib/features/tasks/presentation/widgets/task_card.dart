import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_surface.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:qdone/features/tasks/presentation/utils/task_visual_tokens.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_checklist.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_glyph.dart';

class TaskCard extends StatefulWidget {
  const TaskCard({
    super.key,
    required this.task,
    required this.onDone,
    required this.onRestore,
    required this.onDelete,
    required this.onSnooze,
    required this.onReschedule,
    required this.onEdit,
    this.onSubtaskChange,
  });

  final Task task;
  final VoidCallback onDone;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final VoidCallback onSnooze;
  final VoidCallback onReschedule;
  final VoidCallback onEdit;
  final Future<void> Function(String id, bool done)? onSubtaskChange;

  @override
  State<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<TaskCard> {
  bool _expanded = false;
  bool _stepsExpanded = false;

  Task get task => widget.task;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final status = TaskVisualTokens.statusOf(task, now);
    final accent = TaskVisualTokens.colorForStatusIn(context, status);
    final muted =
        status == TaskStatus.completed || status == TaskStatus.archived;
    final details = _expanded
        ? _ExpandedTaskDetails(
            task: task,
            onEdit: widget.onEdit,
            onArchive: widget.onDelete,
          )
        : const SizedBox(width: double.infinity);

    final t = AppColors.tokens(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: QDoneShape.adapt(
          context,
          monochrome: taskControlShape.copyWith(
            side: BorderSide(color: t.line.withValues(alpha: .70)),
          ),
          radius: 17,
          cut: 21,
        ),
        color: context.isClassicQDone
            ? t.surface.withValues(alpha: t.isLight ? .96 : .84)
            : (muted ? t.mutedSurface : t.surface),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 6, 7),
            child: Row(
              children: <Widget>[
                _StatusControl(
                  status: status,
                  accent: accent,
                  onDone: widget.onDone,
                  onRestore: widget.onRestore,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: _CompactTaskSummary(
                    task: task,
                    status: status,
                    accent: accent,
                    muted: muted,
                    now: now,
                  ),
                ),
                _CompactIconButton(
                  tooltip: _expanded ? 'Свернуть задачу' : 'Развернуть задачу',
                  semanticLabel: _expanded
                      ? 'Свернуть подробности задачи'
                      : 'Развернуть подробности задачи',
                  icon: TaskGlyph.chevron,
                  color: context.isClassicQDone
                      ? accent
                      : AppColors.subdued(context),
                  turns: _expanded ? 0.5 : 0,
                  onTap: _toggleExpanded,
                ),
                _CompactIconButton(
                  tooltip: 'Открыть задачу',
                  semanticLabel: 'Открыть задачу на весь экран',
                  icon: TaskGlyph.expand,
                  color: context.isClassicQDone
                      ? AppColors.secondaryFor(context)
                      : AppColors.subdued(context),
                  onTap: () {
                    TaskHaptics.tap();
                    context.push('/focus/${Uri.encodeComponent(task.id)}');
                  },
                ),
              ],
            ),
          ),
          // In the original list a closed row stayed a single compact task,
          // including when it had a checklist. The same idempotent mutation
          // and virtualized checklist are shared by both presentations.
          if (task.subtasks.isNotEmpty &&
              (!context.isClassicQDone || _expanded))
            Padding(
              padding: context.isClassicQDone
                  ? const EdgeInsets.symmetric(horizontal: 12)
                  : EdgeInsets.zero,
              child: TaskChecklistShelf(
                standalone: context.isClassicQDone,
                items: task.subtasks,
                expanded: _stepsExpanded,
                onExpand: () =>
                    setState(() => _stepsExpanded = !_stepsExpanded),
                onChange: muted || task.isCompletedOccurrenceProjection
                    ? null
                    : widget.onSubtaskChange,
              ),
            ),
          if (MediaQuery.disableAnimationsOf(context))
            details
          else
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: details,
              ),
            ),
        ],
      ),
    );
  }

  void _toggleExpanded() {
    TaskHaptics.tap();
    setState(() {
      _expanded = !_expanded;
      _stepsExpanded = _expanded;
    });
  }
}

class _CompactTaskSummary extends StatelessWidget {
  const _CompactTaskSummary({
    required this.task,
    required this.status,
    required this.accent,
    required this.muted,
    required this.now,
  });

  final Task task;
  final TaskStatus status;
  final Color accent;
  final bool muted;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final categoryColor = AppColors.tokens(context).isLight
        ? AppColors.secondaryFor(context)
        : Color(task.category.colorValue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          task.title,
          maxLines: MediaQuery.textScalerOf(context).scale(14) > 19 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            decoration: muted ? TextDecoration.lineThrough : null,
            color: muted
                ? AppColors.subdued(context)
                : AppColors.foreground(context),
          ),
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 7,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule_rounded, size: 13, color: accent),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    _compactDateLabel(task, now),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: status == TaskStatus.overdue
                          ? accent
                          : AppColors.subdued(context),
                      fontWeight: status == TaskStatus.overdue
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: categoryColor.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                task.category.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: TaskVisualTokens.categoryInkIn(context, categoryColor),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ExpandedTaskDetails extends StatelessWidget {
  const _ExpandedTaskDetails({
    required this.task,
    required this.onEdit,
    required this.onArchive,
  });

  final Task task;
  final VoidCallback onEdit;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: AppColors.line(context).withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (task.description?.trim().isNotEmpty ?? false) ...<Widget>[
              Text(
                task.description!.trim(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.subdued(context),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
            ],
            if ((task.description?.trim().isEmpty ?? true) &&
                task.subtasks.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Описание и подзадачи пока не добавлены.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.subdued(context),
                  ),
                ),
              ),
            Row(
              children: <Widget>[
                _ActionButton(
                  icon: Icons.edit_rounded,
                  label: 'Изменить',
                  color: AppColors.primaryFor(context),
                  onTap: onEdit,
                ),
                const SizedBox(width: 8),
                _ActionButton(
                  icon: task.isArchived
                      ? Icons.inventory_2_rounded
                      : Icons.archive_outlined,
                  label: task.isArchived ? 'В архиве' : 'В архив',
                  color: AppColors.subdued(context),
                  onTap: task.isArchived ? null : onArchive,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusControl extends StatelessWidget {
  const _StatusControl({
    required this.status,
    required this.accent,
    required this.onDone,
    required this.onRestore,
  });

  final TaskStatus status;
  final Color accent;
  final VoidCallback onDone;
  final VoidCallback onRestore;

  void _handleTap() {
    TaskHaptics.tap();
    if (status == TaskStatus.completed || status == TaskStatus.archived) {
      onRestore();
    } else {
      onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final glyph = TaskGlyph.forStatus(status);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final semanticLabel = switch (status) {
      TaskStatus.completed => 'Вернуть выполненную задачу',
      TaskStatus.archived => 'Вернуть задачу из архива',
      TaskStatus.overdue => 'Отметить просроченную задачу выполненной',
      TaskStatus.active => 'Отметить задачу выполненной',
    };
    return Semantics(
      button: true,
      checked: status == TaskStatus.completed,
      label: semanticLabel,
      child: QDoneTapFeedback(
        onTap: _handleTap,
        borderRadius: BorderRadius.circular(14),
        builder: (context, tapped) => SizedBox.square(
          dimension: 48,
          child: Center(
            child: AnimatedScale(
              scale: tapped && !reduceMotion ? 0.93 : 1,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 125),
              curve: Curves.easeOutCubic,
              child: DecoratedBox(
                decoration: QDoneShape.surface(
                  context,
                  BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: accent.withValues(
                      alpha: tapped
                          ? .13
                          : status == TaskStatus.completed
                          ? .08
                          : 0,
                    ),
                  ),
                  radius: 9,
                  cut: 13,
                ),
                child: SizedBox.square(
                  dimension: 28,
                  child: Center(
                    child: context.isClassicQDone
                        ? _ClassicStatusMark(
                            status: status,
                            color: accent,
                            pressed: tapped,
                          )
                        : TaskGlyphIcon(glyph, color: accent),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 0.5.12's circular completion box; painted only when a row changes and
/// kept inside the same 48dp accessible target as the modern mark.
class _ClassicStatusMark extends StatelessWidget {
  const _ClassicStatusMark({
    required this.status,
    required this.color,
    required this.pressed,
  });
  final TaskStatus status;
  final Color color;
  final bool pressed;
  @override
  Widget build(BuildContext context) {
    final done = status == TaskStatus.completed;
    final icon = TaskVisualTokens.statusIcon(status);
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light
        ? Colors.black
        : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? color : color.withValues(alpha: pressed ? .20 : 0),
        border: Border.all(
          color: color.withValues(alpha: pressed ? 1 : .82),
          width: 1.3,
        ),
      ),
      child: SizedBox.square(
        dimension: 24,
        child: icon == null
            ? null
            : Icon(icon, size: 15, color: done ? foreground : color),
      ),
    );
  }
}

class _CompactIconButton extends StatelessWidget {
  const _CompactIconButton({
    required this.tooltip,
    required this.semanticLabel,
    required this.icon,
    required this.color,
    required this.onTap,
    this.turns = 0,
  });

  final String tooltip;
  final String semanticLabel;
  final TaskGlyph icon;
  final Color color;
  final VoidCallback onTap;
  final double turns;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: QDoneMaterialTapFeedback(
        onTap: onTap,
        semanticLabel: semanticLabel,
        borderRadius: BorderRadius.circular(14),
        flashColor: color.withValues(alpha: 0.2),
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: AnimatedRotation(
              turns: turns,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: TaskGlyphIcon(icon, size: 20, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Tooltip(
        message: label,
        child: QDoneMaterialTapFeedback(
          onTap: onTap == null
              ? null
              : () {
                  TaskHaptics.tap();
                  onTap?.call();
                },
          semanticLabel: label,
          borderRadius: BorderRadius.circular(14),
          flashColor: color.withValues(alpha: 0.18),
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  icon,
                  size: 18,
                  color: color.withValues(alpha: onTap == null ? 0.45 : 1),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: color.withValues(alpha: onTap == null ? 0.45 : 1),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _compactDateLabel(Task task, DateTime now) {
  final due = task.dueDateTime;
  final today = DateTime.utc(now.year, now.month, now.day);
  final dueDay = DateTime.utc(due.year, due.month, due.day);
  final difference = dueDay.difference(today).inDays;
  final time = _timeLabel(due);
  return switch (difference) {
    0 => 'Сегодня, $time',
    1 => 'Завтра, $time',
    -1 => 'Вчера, $time',
    _ => '${_twoDigits(due.day)}.${_twoDigits(due.month)}, $time',
  };
}

String _timeLabel(DateTime dateTime) {
  return '${_twoDigits(dateTime.hour)}:${_twoDigits(dateTime.minute)}';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
