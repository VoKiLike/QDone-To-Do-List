import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';
import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:qdone/core/widgets/qdone_close_button.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/modal_glass_surface.dart';
import 'package:qdone/core/widgets/qdone_modal_presenter.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/services/reminder_time_factory.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_checklist.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_surface.dart';

class TaskFormSheet extends StatefulWidget {
  const TaskFormSheet({
    super.key,
    this.initialTask,
    this.initialTitle,
    this.initialPriority,
    this.initialEnergy,
    this.initialCategory,
    this.initialRepeat,
    this.initialReminderMinutes,
    this.initialDescription,
    this.initialSubtasks = const [],
    this.initialDate,
    this.initialTime,
    this.initialAttention = const {},
    this.guideTitle = false,
    this.defaultReminderMinutes = 15,
    this.notificationsEnabled = true,
    this.notificationService,
    this.reminderPermissionGate,
    required this.onSubmit,
  });

  final Task? initialTask;
  final String? initialTitle;
  final TaskPriority? initialPriority;
  final EnergyLevel? initialEnergy;
  final TaskCategory? initialCategory;
  final RecurrenceType? initialRepeat;
  // null: normal defaults; -1: explicitly disabled; >=0: selected lead time.
  final int? initialReminderMinutes;
  final String? initialDescription;
  final List<TaskSubtask> initialSubtasks;
  final DateTime? initialDate;
  final TimeOfDay? initialTime;
  final Map<TaskFormField, String> initialAttention;
  final bool guideTitle;
  final int defaultReminderMinutes;
  final bool notificationsEnabled;
  final NotificationService? notificationService;
  final ReminderPermissionGate? reminderPermissionGate;
  final Future<void> Function(TaskFormValue value) onSubmit;

  @override
  State<TaskFormSheet> createState() => _TaskFormSheetState();
}

class _TaskFormSheetState extends State<TaskFormSheet>
    with WidgetsBindingObserver {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _customCategoryController;
  late DateTime _date;
  late TimeOfDay _time;
  late TaskPriority _priority;
  late EnergyLevel _energy;
  late TaskCategory _category;
  late bool _customCategoryEnabled;
  late bool _reminderEnabled;
  late int _leadMinutes;
  int? _secondMinutes;
  bool _remindersTouched = false;
  bool _replaceLegacyReminders = false;
  bool _checkingPermissions = false;
  late final ReminderPermissionGate? _gate;
  NotificationCapabilityStatus? _capability;
  String? _permissionError;
  final _titleFocus = FocusNode();
  final _formScroll = ScrollController();
  late RecurrenceType _recurrenceType;
  late int _recurrenceInterval;
  late RecurrenceIntervalUnit _recurrenceIntervalUnit;
  late final List<TimeOfDay> _timesOfDay;
  late List<TaskSubtask> _subtasks;
  final _checklistPanel = GlobalKey();
  final _deadlinePanel = GlobalKey();
  bool _showMissingSubtask = false;
  late final _attention = Map<TaskFormField, String>.of(
    widget.initialAttention,
  );
  String? _saveError;
  bool _saving = false;
  bool _awaitingPastDeadline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final service = widget.notificationService;
    _gate =
        widget.reminderPermissionGate ??
        (service == null ? null : ReminderPermissionGate(service));
    final task = widget.initialTask;
    final proposed = DateTime.now().add(const Duration(minutes: 30));
    _subtasks = [...(task?.subtasks ?? widget.initialSubtasks)];
    _titleController = TextEditingController(
      text: task?.title ?? widget.initialTitle ?? '',
    );
    _descriptionController = TextEditingController(
      text: task?.description ?? widget.initialDescription ?? '',
    );
    _date = task?.dueDate ?? widget.initialDate ?? proposed;
    _time =
        task?.dueTime ?? widget.initialTime ?? TimeOfDay.fromDateTime(proposed);
    _priority = task?.priority ?? widget.initialPriority ?? TaskPriority.medium;
    _energy = task?.energyLevel ?? widget.initialEnergy ?? EnergyLevel.medium;
    _category =
        task?.category ?? widget.initialCategory ?? TaskFormCategories.personal;
    _customCategoryEnabled = !TaskFormCategories.isPreset(_category);
    _customCategoryController = TextEditingController(
      text: _customCategoryEnabled ? _category.name : '',
    );
    _reminderEnabled =
        task?.reminders.any((r) => r.isEnabled) ??
        (widget.initialReminderMinutes == null
            ? widget.notificationsEnabled
            : widget.initialReminderMinutes! >= 0);
    final offsets = task == null
        ? <int>[]
        : [
            for (final r in task.reminders)
              task.dueDateTime.difference(r.dateTime).inMinutes,
          ];
    _leadMinutes = offsets.isEmpty
        ? (widget.initialReminderMinutes != null &&
                  widget.initialReminderMinutes! >= 0
              ? widget.initialReminderMinutes!
              : widget.defaultReminderMinutes)
        : offsets.first;
    _secondMinutes = offsets.length > 1 ? offsets[1] : null;
    if (_reminderEnabled) unawaited(_checkPermissions());
    final recurrenceRule = task?.recurrenceRule;
    _recurrenceType =
        recurrenceRule?.type ?? widget.initialRepeat ?? RecurrenceType.none;
    _recurrenceInterval = (recurrenceRule?.interval ?? 1).clamp(1, 999).toInt();
    _recurrenceIntervalUnit =
        recurrenceRule?.intervalUnit ?? RecurrenceIntervalUnit.days;
    _timesOfDay = <TimeOfDay>{
      ...?recurrenceRule?.timesOfDay,
    }.where((t) => t != _time).toList();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _titleFocus.dispose();
    _formScroll.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _customCategoryController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _reminderEnabled) {
      unawaited(_checkPermissions());
    }
  }

  Future<void> _checkPermissions([Future<bool> Function()? request]) async {
    final service = widget.notificationService;
    if (service == null || _checkingPermissions) return;
    _checkingPermissions = true;
    try {
      final granted = await request?.call();
      final capability = await service.capabilityStatus();
      if (mounted) {
        setState(() {
          _capability = capability;
          _permissionError = granted == false
              ? 'Доступ не изменился. Проверьте разрешения QDone в настройках Android.'
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _permissionError = 'Не удалось проверить разрешения Android.',
        );
      }
    } finally {
      _checkingPermissions = false;
    }
  }

  bool get _hasComplexReminders {
    final task = widget.initialTask;
    if (task == null || _replaceLegacyReminders) return false;
    return task.reminders.length > 2 ||
        task.reminders.any(
          (r) =>
              !r.isEnabled ||
              task.dueDateTime.difference(r.dateTime).isNegative ||
              task.dueDateTime.difference(r.dateTime).inMinutes > 525600,
        );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final creating = widget.initialTask == null;
    final text = Theme.of(context).textTheme;
    final base = UnderlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: BorderSide(color: t.line),
    );
    // Flutter 3.38 InputDecorator reads ThemeData (not a nested InputDecorationTheme).
    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: Theme.of(context).inputDecorationTheme.copyWith(
          filled: false,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 10,
            horizontal: 2,
          ),
          border: base,
          enabledBorder: base,
          focusedBorder: base.copyWith(
            borderSide: BorderSide(color: t.primary, width: 2),
          ),
        ),
      ),
      child: ModalGlassSurface(
        borderRadius: 22,
        padding: EdgeInsets.zero,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .92,
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              // A fixed footer on a short screen would hide the field and keyboard.
              final inline =
                  bounds.maxHeight < 380 ||
                  (bounds.maxHeight < 520 &&
                      MediaQuery.textScalerOf(context).scale(16) > 24);
              final save = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_attention.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Уточните ${_attention.entries.map((e) => e.value.isEmpty ? e.key.label : "${e.key.label} («${e.value}»)").join(", ")}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  if (_saveError != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _saveError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: t.primary,
                      foregroundColor: t.isLight
                          ? t.accentForeground
                          : t.canvas,
                      shape: QDoneShape.adapt(
                        context,
                        monochrome: taskControlShape,
                        radius: 17,
                        cut: 20,
                      ),
                      minimumSize: const Size(48, 52),
                    ),
                    onPressed: _saving || _attention.isNotEmpty
                        ? null
                        : _handleSubmitTap,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            creating ? Icons.add_rounded : Icons.done_rounded,
                          ),
                    label: Text(
                      creating ? 'Создать задачу' : 'Сохранить изменения',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              );
              return SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
                      child: Row(
                        children: [
                          Container(width: 4, height: 24, color: t.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                creating ? 'Новая задача' : 'Изменить задачу',
                                style: text.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          QDoneCloseButton(
                            tooltip: 'Закрыть',
                            onPressed: _saving
                                ? null
                                : () => QDoneModalPresenter.close(context),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: t.line),
                    Flexible(
                      child: SingleChildScrollView(
                        controller: _formScroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: widget.guideTitle
                                  ? TourTarget.name.key
                                  : null,
                              controller: _titleController,
                              focusNode: _titleFocus,
                              textCapitalization: TextCapitalization.sentences,
                              textInputAction: TextInputAction.next,
                              style: text.titleLarge,
                              maxLines: 2,
                              minLines: 1,
                              decoration: const InputDecoration(
                                labelText: 'Название',
                                hintText: 'Что нужно сделать?',
                              ),
                            ),
                            TextField(
                              controller: _descriptionController,
                              minLines: 1,
                              maxLines: 6,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                labelText: 'Описание',
                                hintText: 'Необязательно',
                              ),
                            ),
                            _deadline(context),
                            _checklist(context),
                            _parameters(context),
                            _schedule(context),
                            _notifications(context),
                            if (inline) ...[const SizedBox(height: 10), save],
                          ],
                        ),
                      ),
                    ),
                    if (!inline)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                        child: save,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _deadline(BuildContext context) {
    final fmtDate = MaterialLocalizations.of(context).formatCompactDate;
    return _FormSection(
      key: _deadlinePanel,
      title: 'Срок',
      child: LayoutBuilder(
        builder: (context, c) {
          final dateButton = TaskFormPickerButton(
            icon: Icons.calendar_today_rounded,
            label: _attention.containsKey(TaskFormField.date)
                ? 'Выбрать дату'
                : fmtDate(_date),
            hint: 'Выбрать дату',
            onTap: _pickDate,
          );
          final timeButton = TaskFormPickerButton(
            icon: Icons.schedule_rounded,
            label: _attention.containsKey(TaskFormField.time)
                ? 'Выбрать время'
                : _time.format(context),
            hint: 'Выбрать время',
            onTap: _pickTime,
          );
          if (MediaQuery.textScalerOf(context).scale(14) > 22 ||
              c.maxWidth < 245) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [dateButton, const SizedBox(height: 6), timeButton],
            );
          }
          return Row(
            children: [
              Expanded(flex: 3, child: dateButton),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: timeButton),
            ],
          );
        },
      ),
    );
  }

  Widget _checklist(BuildContext context) {
    return _FormSection(
      key: _checklistPanel,
      title: 'Подзадачи',
      child: TaskChecklistEditor(
        items: _subtasks,
        validate: _showMissingSubtask,
        readOnly:
            _saving ||
            (widget.initialTask?.isCompleted ?? false) ||
            (widget.initialTask?.isArchived ?? false),
        onChanged: (items) => _subtasks = items,
      ),
    );
  }

  Widget _parameters(BuildContext context) {
    return _FormSection(
      title: 'Параметры',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskFormScale<TaskPriority>(
            label: 'Приоритет',
            value: _priority,
            values: TaskPriority.values,
            itemLabel: (v) => v.label,
            onChanged: (v) => setState(() {
              _priority = v;
              _attention.remove(TaskFormField.priority);
            }),
          ),
          if (_attention.containsKey(TaskFormField.priority))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () =>
                    setState(() => _attention.remove(TaskFormField.priority)),
                child: Text('Оставить приоритет: ${_priority.label}'),
              ),
            ),
          TaskFormScale<EnergyLevel>(
            label: 'Энергия',
            value: _energy,
            values: EnergyLevel.values,
            itemLabel: (v) => ['Низкая', 'Средняя', 'Высокая'][v.index],
            onChanged: (v) => setState(() => _energy = v),
          ),
          TaskFormCategorySelector(
            selected: _category,
            customEnabled: _customCategoryEnabled,
            customController: _customCategoryController,
            onPresetSelected: (v) => setState(() {
              _category = v;
              _customCategoryEnabled = false;
            }),
            onCustomSelected: () =>
                setState(() => _customCategoryEnabled = true),
            onCustomChanged: (_) {},
          ),
        ],
      ),
    );
  }

  Widget _schedule(BuildContext context) {
    final fmtDate = MaterialLocalizations.of(context).formatCompactDate;
    final text = Theme.of(context).textTheme;
    final t = AppColors.tokens(context);
    return _FormSection(
      title: 'Расписание',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskFormSelect<RecurrenceType>(
            key: const ValueKey('task-repeat'),
            title: 'Повтор задачи',
            icon: Icons.repeat_rounded,
            value: _recurrenceType,
            options: RecurrenceType.values,
            label: (v) => v.label,
            onChanged: (v) => setState(() {
              _recurrenceType = v;
              _attention.remove(TaskFormField.repeat);
            }),
          ),
          if (_recurrenceType == RecurrenceType.custom)
            TaskFormIntervalEditor(
              value: _recurrenceInterval,
              unit: _recurrenceIntervalUnit,
              onValueChanged: (v) => setState(() => _recurrenceInterval = v),
              onUnitChanged: (v) => setState(() => _recurrenceIntervalUnit = v),
            ),
          if (_usesFixedTimes)
            TaskFormMultipleTimesEditor(
              times: _timesOfDay,
              onAdd: _addRepeatTime,
              onRemove: (time) => setState(() => _timesOfDay.remove(time)),
            ),
          if (_recurrenceType != RecurrenceType.none)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _usesFixedTimes
                    ? 'Время: ${_effectiveRecurrenceTimes.map((v) => v.format(context)).join(', ')}'
                    : 'Отсчёт интервала: ${fmtDate(_date)}, ${_time.format(context)}',
                style: text.bodySmall?.copyWith(color: t.subdued),
              ),
            ),
        ],
      ),
    );
  }

  Widget _notifications(BuildContext context) {
    final fmtDate = MaterialLocalizations.of(context).formatCompactDate;
    final text = Theme.of(context).textTheme;
    final t = AppColors.tokens(context);
    final now = DateTime.now();
    final due = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    );
    return _FormSection(
      title: 'Уведомления',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Напомнить о задаче'),
            value: _reminderEnabled,
            onChanged: (v) {
              setState(() {
                if (v &&
                    _hasComplexReminders &&
                    !widget.initialTask!.reminders.any((r) => r.isEnabled)) {
                  _replaceLegacyReminders = true;
                  _leadMinutes = widget.defaultReminderMinutes;
                  _secondMinutes = null;
                }
                _reminderEnabled = v;
                _attention.remove(TaskFormField.reminder);
                _remindersTouched = true;
              });
              if (v) unawaited(_checkPermissions());
            },
          ),
          if (_reminderEnabled) ...[
            if (_hasComplexReminders) ...[
              Text(
                'Сохранено напоминаний: ${widget.initialTask!.reminders.length}. При переносе их интервалы и состояние сохранятся.',
              ),
              for (final r in widget.initialTask!.reminders)
                Text(
                  '${fmtDate(r.dateTime)}, ${TimeOfDay.fromDateTime(r.dateTime).format(context)} · ${r.isEnabled ? 'вкл.' : 'выкл.'}',
                  style: text.bodySmall,
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    _replaceLegacyReminders = true;
                    _remindersTouched = true;
                    _leadMinutes = widget.defaultReminderMinutes;
                    _secondMinutes = null;
                  }),
                  child: const Text('Задать новые интервалы вместо этих'),
                ),
              ),
            ] else ...[
              TaskFormOffset(
                key: const ValueKey('first-reminder'),
                minutes: _leadMinutes,
                onChanged: (v) => setState(() {
                  _leadMinutes = v;
                  _attention.remove(TaskFormField.reminder);
                  _remindersTouched = true;
                }),
              ),
              if (_secondMinutes != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Ещё одно напоминание',
                        style: text.titleSmall,
                      ),
                    ),
                    QDoneCloseButton(
                      tooltip: 'Убрать второе напоминание',
                      onPressed: () => setState(() {
                        _secondMinutes = null;
                        _remindersTouched = true;
                      }),
                    ),
                  ],
                ),
                TaskFormOffset(
                  key: const ValueKey('second-reminder'),
                  minutes: _secondMinutes!,
                  onChanged: (v) => setState(() {
                    _secondMinutes = v;
                    _remindersTouched = true;
                  }),
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TaskFormAddAction(
                    onPressed: () => setState(() {
                      _secondMinutes = _leadMinutes == 0 ? 15 : 0;
                      _remindersTouched = true;
                    }),
                    icon: Icons.add_alarm_rounded,
                    label: 'Добавить второе напоминание',
                  ),
                ),
              Text(
                _preview(due, now),
                style: text.bodySmall?.copyWith(color: t.subdued),
              ),
            ],
            if (!widget.notificationsEnabled)
              const Text(
                'Уведомления выключены в QDone. Включите их в меню приложения: расписание сохранится.',
              )
            else if (_capability != null &&
                !_capability!.notificationsEnabled) ...[
              Text(
                _capability!.postPermissionEnabled
                    ? 'Канал «Задачи QDONE» выключен в Android. Включите его, чтобы получать сигналы.'
                    : 'Android блокирует уведомления QDone. Задача сохранится, но уведомление не появится.',
              ),
              Wrap(
                children: [
                  if (!_capability!.postPermissionEnabled)
                    TextButton(
                      onPressed: () => _checkPermissions(() async {
                        final gate = _gate;
                        if (gate == null) return false;
                        final result = await gate.check(explicit: true);
                        return result.status == ReminderAccessStatus.ready;
                      }),
                      child: const Text('Разрешить уведомления'),
                    ),
                  TextButton(
                    onPressed: () => _checkPermissions(
                      widget
                          .notificationService!
                          .openAndroidNotificationSettings,
                    ),
                    child: const Text('Настройки Android'),
                  ),
                ],
              ),
            ] else if (_capability != null &&
                !_capability!.exactAlarmsEnabled) ...[
              const Text(
                'Без точных сигналов Android может отложить уведомление.',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _checkPermissions(
                    widget.notificationService!.requestExactAlarmPermission,
                  ),
                  child: const Text('Разрешить точное время'),
                ),
              ),
            ],
            if (_permissionError != null)
              Text(_permissionError!, style: text.bodySmall),
          ],
        ],
      ),
    );
  }

  String _preview(DateTime due, DateTime now) {
    final offsets = {_leadMinutes, ?_secondMinutes};
    if (_recurrenceType != RecurrenceType.none) {
      return 'Для каждого повтора: ${offsets.map(TaskFormOffset.label).map((s) => s.toLowerCase()).join(' и ')}.';
    }
    final times = _reminderTimes(due, now: now)..sort();
    if (times.isEmpty) {
      return 'Срок прошёл. Измените дату или время, чтобы получить напоминание.';
    }
    return 'В расписании: ${times.map((at) => "${at.day.toString().padLeft(2, '0')}.${at.month.toString().padLeft(2, '0')} в ${TimeOfDay.fromDateTime(at).format(context)}").join(' и ')}.';
  }

  List<DateTime> _reminderTimes(DateTime due, {DateTime? now}) {
    if (!_reminderEnabled) return [];
    final offsets = {_leadMinutes, ?_secondMinutes};
    // Keep an offset template for repeats even when the first event is past.
    if (_recurrenceType != RecurrenceType.none) {
      return [for (final n in offsets) due.subtract(Duration(minutes: n))];
    }
    return {
      for (final n in offsets)
        ...buildDefaultReminderTimes(
          dueDateTime: due,
          enabled: true,
          defaultReminderMinutes: n,
          now: now,
        ),
    }.toList();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: _date,
      firstDate: _date.isBefore(DateTime(2000)) ? _date : DateTime(2000),
      lastDate: _date.isAfter(DateTime(2200)) ? _date : DateTime(2200),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _attention.remove(TaskFormField.date);
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTaskTimePicker(context, _time);
    if (picked != null && mounted) {
      setState(() {
        _time = picked;
        _attention.remove(TaskFormField.time);
        _timesOfDay.remove(picked);
      });
    }
  }

  Future<void> _addRepeatTime() async {
    final picked = await showTaskTimePicker(context, TimeOfDay.now());
    if (picked != null && mounted) {
      if (picked == _time || _timesOfDay.contains(picked)) return;
      setState(() => _timesOfDay.add(picked));
    }
  }

  Future<void> _handleSubmitTap() async {
    unawaited(TaskHaptics.tap());
    FocusManager.instance.primaryFocus?.unfocus();
    await _submit();
  }

  Future<void> _submit() async {
    if (_saving || _awaitingPastDeadline || _attention.isNotEmpty) return;
    if (_titleController.text.trim().isEmpty) {
      setState(() => _saveError = 'Введите название задачи');
      _titleFocus.requestFocus();
      if (_formScroll.hasClients) _formScroll.jumpTo(0);
      return;
    }
    if (_recurrenceType == RecurrenceType.custom && _recurrenceInterval < 1) {
      setState(() => _saveError = 'Укажите интервал повтора от 1 до 999.');
      return;
    }
    if (_reminderEnabled &&
        !_hasComplexReminders &&
        _secondMinutes == _leadMinutes) {
      setState(
        () => _saveError = 'Выберите разное время для двух напоминаний.',
      );
      return;
    }
    if (_subtasks.any((step) => step.title.trim().isEmpty)) {
      setState(() => _showMissingSubtask = true);
      final panel = _checklistPanel.currentContext;
      if (panel != null) {
        unawaited(Scrollable.ensureVisible(panel, alignment: .1));
      }
      return;
    }
    final dueDateTime = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _effectiveDueTime.hour,
      _effectiveDueTime.minute,
    );
    if (dueDateTime.year != _date.year ||
        dueDateTime.month != _date.month ||
        dueDateTime.day != _date.day ||
        dueDateTime.hour != _effectiveDueTime.hour ||
        dueDateTime.minute != _effectiveDueTime.minute) {
      setState(
        () =>
            _saveError = 'Такого местного времени нет. Выберите другое время.',
      );
      return;
    }
    if (_reminderEnabled &&
        _recurrenceType == RecurrenceType.none &&
        dueDateTime.isBefore(DateTime.now()) &&
        (widget.initialTask?.dueDateTime != dueDateTime || _remindersTouched)) {
      _awaitingPastDeadline = true;
      bool? withoutReminder;
      try {
        withoutReminder = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('Срок уже прошёл'),
            content: const Text(
              'Android не отправит уведомление задним числом. Вернитесь к сроку или сохраните задачу без напоминания.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Вернуться к сроку'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Без напоминания'),
              ),
            ],
          ),
        );
      } finally {
        _awaitingPastDeadline = false;
      }
      if (!mounted) return;
      if (withoutReminder != true) {
        final panel = _deadlinePanel.currentContext;
        if (panel != null && panel.mounted) {
          unawaited(Scrollable.ensureVisible(panel, alignment: .1));
        }
        return;
      }
      setState(() {
        _reminderEnabled = false;
        _remindersTouched = true;
      });
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final times = _reminderTimes(dueDateTime);
      final preserved =
          widget.initialTask?.reminders.any(
            (r) => r.isEnabled && r.dateTime.isAfter(DateTime.now()),
          ) ??
          false;
      final wantsReminder =
          _reminderEnabled &&
          (times.isNotEmpty || (_hasComplexReminders && preserved));
      final gate = _gate;
      ReminderAccessResult? access;
      if (wantsReminder && widget.notificationsEnabled && gate != null) {
        access = await gate.check();
        if (!mounted) return;
      }
      final messenger = ScaffoldMessenger.maybeOf(context);
      final service = widget.notificationService;
      await widget.onSubmit(
        TaskFormValue(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          dueDate: _date,
          dueTime: _effectiveDueTime,
          priority: _priority,
          category: _customCategoryEnabled ? _customCategory() : _category,
          energyLevel: _energy,
          recurrenceRule: _effectiveRule,
          subtasks: List.unmodifiable(
            _subtasks
                .where((s) => s.title.trim().isNotEmpty)
                .map((s) => s.copyWith(title: s.title.trim())),
          ),
          preserveReminderOffsets:
              widget.initialTask != null &&
              (_remindersTouched == false ||
                  (_reminderEnabled && _hasComplexReminders)),
          keepSecondaryReminders: false,
          reminderTimes: times,
        ),
      );
      if (mounted) {
        QDoneModalPresenter.close(context);
        final problem = wantsReminder && !widget.notificationsEnabled
            ? 'Напоминания выключены в настройках QDone.'
            : access != null && access.status != ReminderAccessStatus.ready
            ? access.message
            : null;
        if (problem != null && messenger != null && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('Задача сохранена. $problem'),
                action: access?.canOpenSettings == true && service != null
                    ? SnackBarAction(
                        label: 'Настройки',
                        onPressed: () async {
                          if (!await service
                                  .openAndroidNotificationSettings() &&
                              messenger.mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Android → Настройки → Приложения → QDone → Уведомления.',
                                ),
                              ),
                            );
                          }
                        },
                      )
                    : null,
              ),
            );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = 'Не удалось сохранить задачу. Черновик остался в форме.';
        });
      }
    }
  }

  TaskCategory _customCategory() {
    final name = _customCategoryController.text.trim();
    final safeName = name.isEmpty ? 'Своя' : name;
    final slug = safeName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-zа-яё0-9]+', unicode: true), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return TaskCategory(
      id: 'custom-${slug.isEmpty ? safeName.hashCode.abs() : slug}',
      name: safeName,
      colorValue: 0xFF2DD4BF,
    );
  }

  RecurrenceRule get _effectiveRule {
    final initial = widget.initialTask;
    final old = initial?.recurrenceRule;
    final kept =
        old != null &&
            old.type == _recurrenceType &&
            old.interval == _effectiveRecurrenceInterval &&
            old.intervalUnit == _effectiveRecurrenceIntervalUnit
        ? old
        : null;
    final sameDate = DateUtils.isSameDay(initial?.dueDate, _date);
    return RecurrenceRule(
      type: _recurrenceType,
      interval: _effectiveRecurrenceInterval,
      intervalUnit: _effectiveRecurrenceIntervalUnit,
      timesOfDay: _effectiveRecurrenceTimes,
      // Editing only a title in February must not turn a 31st rule into a 28th.
      startDate: sameDate ? kept?.startDate ?? _date : _date,
      selectedWeekdays: kept?.selectedWeekdays ?? const [],
      selectedMonthDays: kept?.selectedMonthDays ?? const [],
      endDate: kept?.endDate,
      isEnabled: _recurrenceType != RecurrenceType.none,
    );
  }

  int get _effectiveRecurrenceInterval {
    return _recurrenceType == RecurrenceType.custom
        ? _recurrenceInterval.clamp(1, 999).toInt()
        : 1;
  }

  RecurrenceIntervalUnit get _effectiveRecurrenceIntervalUnit {
    return _recurrenceType == RecurrenceType.custom
        ? _recurrenceIntervalUnit
        : RecurrenceIntervalUnit.days;
  }

  TimeOfDay get _effectiveDueTime => _time;

  bool get _usesFixedTimes =>
      _recurrenceType != RecurrenceType.none &&
      !(_recurrenceType == RecurrenceType.custom &&
          _recurrenceIntervalUnit.isElapsed);

  List<TimeOfDay> get _effectiveRecurrenceTimes {
    if (!_usesFixedTimes) {
      return const <TimeOfDay>[];
    }
    final source = <TimeOfDay>[_time, ..._timesOfDay];
    final unique = <String, TimeOfDay>{};
    for (final time in source) {
      unique['${time.hour}:${time.minute}'] = time;
    }
    final times = unique.values.toList()
      ..sort((a, b) {
        final left = a.hour * 60 + a.minute;
        final right = b.hour * 60 + b.minute;
        return left.compareTo(right);
      });
    return List<TimeOfDay>.unmodifiable(times);
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({super.key, required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Divider(color: t.line, height: 1)),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class TaskFormValue {
  const TaskFormValue({
    required this.title,
    this.description,
    required this.dueDate,
    required this.dueTime,
    required this.priority,
    required this.category,
    required this.energyLevel,
    required this.recurrenceRule,
    required this.reminderTimes,
    this.subtasks = const [],
    this.preserveReminderOffsets = false,
    this.keepSecondaryReminders = false,
  });

  final String title;
  final String? description;
  final DateTime dueDate;
  final TimeOfDay dueTime;
  final TaskPriority priority;
  final TaskCategory category;
  final EnergyLevel energyLevel;
  final RecurrenceRule recurrenceRule;
  final List<DateTime> reminderTimes;
  final List<TaskSubtask> subtasks;
  final bool preserveReminderOffsets;
  final bool keepSecondaryReminders;
}
