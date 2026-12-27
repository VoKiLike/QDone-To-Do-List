import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/services/reminder_time_factory.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:uuid/uuid.dart';

class KeeperCardActions {
  static List<TaskSubtask> _steps(TaskSuggestion d) => [
    for (final s in d.checklist) TaskSubtask(id: const Uuid().v4(), title: s),
  ];
  static Future<bool> edit(
    BuildContext context,
    WidgetRef ref,
    TaskSuggestion d, {
    bool Function()? isCurrent,
  }) async {
    if (d.keeper?.paused == true || isCurrent?.call() == false) return false;
    final p = d.keeper == null ? null : KeeperReview.fromFields(d.keeper!);
    var saved = false;
    await TaskFormModal.show(
      context,
      ref,
      initialTitle: d.title,
      initialDescription: d.notes,
      initialPriority: p?.priority,
      initialEnergy: p?.energy,
      initialCategory: p?.category,
      initialRepeat: p?.repeat,
      initialReminderMinutes: p?.minutes,
      initialDate: p == null ? d.localDue : p.date,
      initialTime: p == null
          ? (d.localDue == null ? null : TimeOfDay.fromDateTime(d.localDue!))
          : p.time,
      initialAttention: p?.remaining ?? const {},
      initialSubtasks: _steps(d),
      canSubmit: isCurrent,
      onSaved: () => saved = true,
    );
    return saved;
  }

  // Called exclusively from the current card after a user's save gesture.
  static Future<bool> save(
    BuildContext context,
    WidgetRef ref,
    TaskSuggestion d,
    UserSettings prefs, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return false;
    if (d.keeper == null) return edit(context, ref, d, isCurrent: isCurrent);
    if (d.keeper!.paused) return false;
    final p = KeeperReview.fromFields(d.keeper!);
    if (!p.canQuickSave(DateTime.now())) {
      return edit(context, ref, d, isCurrent: isCurrent);
    }
    final due = p.due!, repeat = p.repeat ?? RecurrenceType.none;
    final minutes =
        p.minutes ??
        (prefs.notificationsEnabled ? prefs.defaultReminderMinutes : -1);
    final reminders = minutes < 0
        ? const <DateTime>[]
        : repeat == RecurrenceType.none
        ? buildDefaultReminderTimes(
            dueDateTime: due,
            enabled: true,
            defaultReminderMinutes: minutes,
          )
        : [due.subtract(Duration(minutes: minutes))];
    final warning = reminders.isNotEmpty && prefs.notificationsEnabled
        ? await ref.read(reminderPermissionGateProvider).check()
        : null;
    if (!context.mounted || !isCurrent()) return false;
    if (!due.isAfter(DateTime.now())) {
      return edit(context, ref, d, isCurrent: isCurrent);
    }
    await ref
        .read(tasksControllerProvider.notifier)
        .addTask(
          title: d.title,
          description: d.notes,
          dueDate: p.date!,
          dueTime: p.time!,
          priority: p.priority ?? TaskPriority.medium,
          energyLevel: p.energy ?? EnergyLevel.medium,
          category: p.category,
          subtasks: _steps(d),
          recurrenceRule: RecurrenceRule(
            type: repeat,
            isEnabled: repeat != RecurrenceType.none,
            startDate: p.date,
            timesOfDay: repeat == RecurrenceType.none ? const [] : [p.time!],
          ),
          reminderTimes: reminders,
        );
    if (context.mounted) {
      final msg = !prefs.notificationsEnabled && reminders.isNotEmpty
          ? 'Напоминания выключены в настройках QDone.'
          : warning?.status == ReminderAccessStatus.ready
          ? null
          : warning?.message;
      if (msg != null) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text('Задача сохранена. $msg')));
      }
    }
    return true;
  }
}
