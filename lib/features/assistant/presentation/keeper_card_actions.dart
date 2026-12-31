import 'package:flutter/material.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:uuid/uuid.dart';

class KeeperCardActions {
  // The KEEPER draft ID is issued by the app and persisted across corrections.
  // Namespace it rather than turning a model span, title, or raw ID into a row ID.
  static String? _creationId(TaskSuggestion d, String? batchId) {
    final keeper = d.keeper;
    return batchId ??
        (keeper == null
            ? null
            : const Uuid().v5(
                Namespace.url.value,
                'ru.qbixteam.qdone/keeper/draft/${keeper.id}',
              ));
  }

  static List<TaskSubtask> _steps(TaskSuggestion d) => [
    for (final s in d.checklist) TaskSubtask(id: const Uuid().v4(), title: s),
  ];
  static Future<bool> edit(
    BuildContext context,
    WidgetRef ref,
    TaskSuggestion d, {
    bool Function()? isCurrent,
    String? creationId,
  }) async {
    if (d.keeper?.paused == true || isCurrent?.call() == false) return false;
    creationId = _creationId(d, creationId);
    if (creationId != null) {
      final existing = await ref
          .read(taskRepositoryProvider)
          .getById(creationId);
      if (!context.mounted || isCurrent?.call() == false) return false;
      if (existing != null) return true;
    }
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
      initialRecurrenceRule: p?.repeatRule,
      initialReminderOffsets: p?.reminderSpec?.offsets,
      initialReminderMinutes: p?.minutes,
      initialDate: p == null ? d.localDue : p.date,
      initialTime: p == null
          ? (d.localDue == null ? null : TimeOfDay.fromDateTime(d.localDue!))
          : p.time,
      initialAttention: p?.remaining ?? const {},
      initialSubtasks: _steps(d),
      canSubmit: isCurrent,
      creationId: creationId,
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
    String? creationId,
  }) async {
    if (!isCurrent()) return false;
    if (d.keeper == null) {
      return edit(
        context,
        ref,
        d,
        isCurrent: isCurrent,
        creationId: creationId,
      );
    }
    if (d.keeper!.paused) return false;
    creationId = _creationId(d, creationId);
    final p = KeeperReview.fromFields(d.keeper!);
    if (!p.canQuickSave(DateTime.now())) {
      return edit(
        context,
        ref,
        d,
        isCurrent: isCurrent,
        creationId: creationId,
      );
    }
    final due = p.due!, rule = p.effectiveRule;
    final spec = p.reminders(
      prefs.notificationsEnabled ? prefs.defaultReminderMinutes : -1,
    );
    List<DateTime> at(DateTime now) =>
        spec.times(due: due, now: now, recurring: rule.isEnabled);
    final reminders = at(DateTime.now());
    final warning = reminders.isNotEmpty && prefs.notificationsEnabled
        ? await ref.read(reminderPermissionGateProvider).check()
        : null;
    if (!context.mounted || !isCurrent()) return false;
    if (!due.isAfter(DateTime.now())) {
      return edit(
        context,
        ref,
        d,
        isCurrent: isCurrent,
        creationId: creationId,
      );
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
          recurrenceRule: rule,
          reminderTimes: at(DateTime.now()),
          creationId: creationId,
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
