import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';
import 'package:flutter/material.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/widgets/qdone_modal_presenter.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

class TaskFormModal {
  const TaskFormModal._();

  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    Task? task,
    bool guideTitle = false,
    ValueChanged<ModalRoute<dynamic>>? onGuideRoute,
    TaskPriority? initialPriority,
    EnergyLevel? initialEnergy,
    TaskCategory? initialCategory,
    RecurrenceType? initialRepeat,
    RecurrenceRule? initialRecurrenceRule,
    List<int>? initialReminderOffsets,
    int? initialReminderMinutes,
    String? initialTitle,
    String? initialDescription,
    List<TaskSubtask> initialSubtasks = const [],
    VoidCallback? onSaved,
    String? creationId,
    bool Function()? canSubmit,
    DateTime? initialDate,
    TimeOfDay? initialTime,
    Map<TaskFormField, String> initialAttention = const {},
  }) {
    final settings =
        ref.read(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    final service = ref.read(notificationServiceProvider);
    return QDoneModalPresenter.showSheet<void>(
      context: context,
      builder: (sheetContext) {
        final route = onGuideRoute == null ? null : ModalRoute.of(sheetContext);
        if (route != null) onGuideRoute!(route);
        return TaskFormSheet(
          initialTask: task,
          guideTitle: guideTitle,
          initialTitle: initialTitle,
          initialPriority: initialPriority,
          initialEnergy: initialEnergy,
          initialCategory: initialCategory,
          initialRepeat: initialRepeat,
          initialRecurrenceRule: initialRecurrenceRule,
          initialReminderOffsets: initialReminderOffsets,
          initialReminderMinutes: initialReminderMinutes,
          initialDescription: initialDescription,
          initialSubtasks: initialSubtasks,
          notificationService: service,
          reminderPermissionGate: ref.read(reminderPermissionGateProvider),
          initialDate: initialDate,
          initialTime: initialTime,
          initialAttention: initialAttention,
          defaultReminderMinutes: settings.defaultReminderMinutes,
          notificationsEnabled: settings.notificationsEnabled,
          onSubmit: (value) async {
            // The editor can outlive its originating chat or permission prompt.
            // Revalidate immediately before the repository transaction.
            if (canSubmit?.call() == false) {
              throw StateError('Черновик больше не актуален.');
            }
            final controller = ref.read(tasksControllerProvider.notifier);
            if (task == null) {
              await controller.addTask(
                title: value.title,
                description: value.description,
                dueDate: value.dueDate,
                dueTime: value.dueTime,
                priority: value.priority,
                category: value.category,
                energyLevel: value.energyLevel,
                recurrenceRule: value.recurrenceRule,
                reminderTimes: value.reminderTimes,
                subtasks: value.subtasks,
                creationId: creationId,
              );
            } else {
              await controller.editTask(
                task: task,
                title: value.title,
                description: value.description,
                dueDate: value.dueDate,
                dueTime: value.dueTime,
                priority: value.priority,
                category: value.category,
                energyLevel: value.energyLevel,
                recurrenceRule: value.recurrenceRule,
                reminderTimes: value.reminderTimes,
                subtasks: value.subtasks,
                preserveReminderOffsets: value.preserveReminderOffsets,
                keepSecondaryReminders: value.keepSecondaryReminders,
              );
            }
            onSaved?.call();
          },
        );
      },
    );
  }
}
