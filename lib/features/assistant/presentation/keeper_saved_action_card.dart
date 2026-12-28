import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/features/assistant/data/keeper_saved_action_service.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';

/// Review of a saved row; separate from creation/editor flow. The sole
/// apply callback is an explicit button tap.
class KeeperSavedActionCard extends StatelessWidget {
  const KeeperSavedActionCard({
    super.key,
    required this.response,
    required this.selected,
    required this.now,
    required this.onChoose,
    required this.onCancel,
    required this.onApply,
  });
  final KeeperSavedResponse response;
  final KeeperSavedCandidate? selected;
  final DateTime now;
  final ValueChanged<KeeperSavedCandidate>? onChoose;
  final VoidCallback? onCancel;
  final VoidCallback? onApply;

  static String actionName(TaskReviewedOperation op) => switch (op) {
    TaskReviewedOperation.reschedule => 'Перенести задачу',
    TaskReviewedOperation.snooze => 'Отложить задачу',
    TaskReviewedOperation.complete => 'Отметить выполненной',
    TaskReviewedOperation.archive => 'Переместить в архив',
    TaskReviewedOperation.restore => 'Восстановить в план',
  };

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final chosen = selected;
    final review = chosen?.review;
    return Material(
      color: t.surface,
      shape: QDoneShape.of(
        context,
        radius: 22,
        cut: 24,
        side: BorderSide(color: t.line.withValues(alpha: .8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Изменение сохранённой задачи',
              style: type.labelMedium?.copyWith(
                color: t.subdued,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (chosen == null) ...[
              Text('Выберите задачу', style: type.titleMedium),
              for (final candidate in response.candidates)
                ListTile(
                  key: ValueKey('assistant-saved-choose-${candidate.task.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    KeeperSavedActionService.safeTitle(candidate.task),
                  ),
                  subtitle: Text(
                    '${KeeperSavedActionService.formatDue(candidate.task.dueDateTime)}'
                    '\n${candidate.task.statusAt(now).label} · ${candidate.task.category.name}'
                    '\nID: ${candidate.task.id}'
                    '${candidate.error == null ? '' : '\n${candidate.error}'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onChoose == null ? null : () => onChoose!(candidate),
                ),
            ] else ...[
              Text(
                KeeperSavedActionService.safeTitle(chosen.task),
                style: type.titleLarge,
              ),
              Text(
                'Текущий срок: ${KeeperSavedActionService.formatDue(chosen.task.dueDateTime)}',
              ),
              Text(
                '${chosen.task.statusAt(now).label} · ${chosen.task.category.name}',
              ),
              Text(
                'ID: ${chosen.task.id}',
                style: type.bodySmall?.copyWith(color: t.subdued),
              ),
              if (review != null) ...[
                const SizedBox(height: 10),
                Text(actionName(review.operation), style: type.titleMedium),
                if (review.due case final due?)
                  Text(
                    'Новый срок: ${KeeperSavedActionService.formatDue(due)}',
                  ),
                if (review.operation == TaskReviewedOperation.snooze)
                  const Text(
                    'Предыдущие напоминания будут заменены одним в новый срок.',
                  ),
                if (review.operation == TaskReviewedOperation.reschedule)
                  const Text('Интервалы существующих напоминаний сохранятся.'),
                if (chosen.task.recurrenceRule.isEnabled &&
                    review.operation == TaskReviewedOperation.complete)
                  const Text(
                    'Будет завершён текущий повтор; следующий останется в плане, если предусмотрен расписанием.',
                  ),
                if (chosen.task.recurrenceRule.isEnabled &&
                    (review.operation == TaskReviewedOperation.reschedule ||
                        review.operation == TaskReviewedOperation.snooze))
                  const Text(
                    'Срок и точка отсчёта серии будут перенесены по обычным правилам задачи.',
                  ),
                if (review.operation == TaskReviewedOperation.archive)
                  const Text(
                    'Повторы и напоминания задачи перестанут быть активными.',
                  ),
                if (review.operation == TaskReviewedOperation.restore)
                  const Text('Задача вернётся в план с сохранённым сроком.'),
                if (review.validationError(now) case final error?)
                  Text(
                    error,
                    style: type.bodySmall?.copyWith(color: t.warning),
                  ),
              ] else if (chosen.error case final error?)
                Text(error, style: type.bodySmall?.copyWith(color: t.warning)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: const ValueKey('assistant-saved-discard'),
                  onPressed: onCancel,
                  child: const Text('Отмена'),
                ),
                if (review != null && review.validationError(now) == null)
                  QDoneActionKey(
                    key: const ValueKey('assistant-saved-apply'),
                    label: 'Подтвердить изменение',
                    icon: Icons.check_rounded,
                    primary: true,
                    onPressed: onApply,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
