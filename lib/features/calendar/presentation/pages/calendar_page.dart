import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qdone/features/calendar/presentation/controllers/calendar_mark_index.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/features/calendar/presentation/controllers/calendar_controller.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/task_calendar_service.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:table_calendar/table_calendar.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime _focusedMonth = ref.read(selectedCalendarDayProvider);

  List<Task>? _indexedSource;
  CalendarMarkIndex? _index;
  PageController? _months; // Owned and disposed by TableCalendar.
  (int, int)? _selectedKey;
  List<Task> _selected = const [];
  int? _indexedDay;

  void _selectDay(DateTime selectedDay, DateTime focusedDay) {
    setState(() => _focusedMonth = focusedDay);
    ref.read(selectedCalendarDayProvider.notifier).state = DateUtils.dateOnly(
      selectedDay,
    );
  }

  void _stepMonth(int by) {
    final months = _months;
    if (months == null ||
        !months.hasClients ||
        months.position.isScrollingNotifier.value) {
      return;
    }
    final page = months.page;
    if (page == null) return;
    final target = page.round() + by;
    if (MediaQuery.disableAnimationsOf(context)) {
      months.jumpToPage(target);
    } else {
      months.animateToPage(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDay = ref.watch(selectedCalendarDayProvider);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final range = TaskDateRange(
      DateTime(_focusedMonth.year, _focusedMonth.month - 1, 1),
      DateTime(_focusedMonth.year, _focusedMonth.month + 2, 0, 23, 59, 59),
    );
    final rangeState = ref.watch(tasksForRangeProvider(range));
    final tasks = rangeState.valueOrNull ?? const <Task>[];
    final settings =
        ref.watch(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    final now = DateTime.now();
    final first = now.subtract(const Duration(days: 365));
    final last = now.add(const Duration(days: 365 * 3));
    final classic = context.isClassicQDone;
    final palette = AppColors.tokens(context);
    // TableCalendar ships fixed grey weekday/weekend text, even in dark mode.
    final dayInk = TextStyle(color: palette.foreground);
    final mutedInk = TextStyle(color: palette.subdued);
    final weekendInk = TextStyle(
      color: Color.lerp(palette.subdued, palette.primary, .22),
      fontWeight: FontWeight.w600,
    );
    final todayKey = now.year * 10000 + now.month * 100 + now.day;
    if (!identical(tasks, _indexedSource) || _indexedDay != todayKey) {
      _index = CalendarMarkIndex(tasks, now);
      _indexedSource = tasks;
      _indexedDay = todayKey;
      _selectedKey = null;
    }
    final key = (
      selectedDay.year * 10000 + selectedDay.month * 100 + selectedDay.day,
      todayKey,
    );
    if (_selectedKey != key) {
      _selected = const TaskCalendarService().tasksForDay(
        tasks,
        selectedDay,
        now: now,
      );
      _selectedKey = key;
    }
    final selectedTasks = _selected;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        header: _CalendarHeader(
          onToday: () {
            final today = DateUtils.dateOnly(DateTime.now());
            _selectDay(today, today);
          },
        ),
        body: (context, top) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(18, top + 8, 18, 0),
              sliver: SliverList.list(
                children: [
                  GlassPanel(
                    borderRadius: 30,
                    child: TableCalendar<CalendarMark>(
                      locale: 'ru_RU',
                      startingDayOfWeek: StartingDayOfWeek.monday,
                      availableGestures: AvailableGestures.horizontalSwipe,
                      pageAnimationEnabled: !reduceMotion,
                      // Chevron navigation requires a nonzero PageController duration.
                      pageAnimationDuration: Duration(
                        milliseconds: reduceMotion ? 1 : 300,
                      ),
                      formatAnimationDuration: Duration(
                        milliseconds: reduceMotion ? 0 : 200,
                      ),
                      daysOfWeekHeight: textScaler
                          .scale(16)
                          .clamp(16, double.infinity),
                      focusedDay: _focusedMonth,
                      firstDay: first,
                      lastDay: last,
                      onCalendarCreated: (controller) => _months = controller,
                      selectedDayPredicate: (day) =>
                          isSameDay(day, selectedDay),
                      eventLoader: (day) => _index!
                          .marks(day)
                          .where(
                            (m) => switch (m) {
                              CalendarMark.overdue =>
                                settings.calendarShowOverdue,
                              CalendarMark.completed =>
                                settings.calendarShowCompleted,
                              CalendarMark.recurring =>
                                settings.calendarShowRecurring,
                              CalendarMark.active => true,
                            },
                          )
                          .toList(growable: false),
                      onDaySelected: _selectDay,
                      onPageChanged: (focused) {
                        setState(() => _focusedMonth = focused);
                      },
                      headerStyle: HeaderStyle(
                        leftChevronVisible: classic,
                        rightChevronVisible: classic,
                        titleCentered: true,
                        formatButtonVisible: false,
                        titleTextFormatter: _calendarTitle,
                        leftChevronIcon: const Icon(Icons.chevron_left_rounded),
                        rightChevronIcon: const Icon(
                          Icons.chevron_right_rounded,
                        ),
                      ),
                      daysOfWeekStyle: DaysOfWeekStyle(
                        weekdayStyle: mutedInk,
                        weekendStyle: weekendInk,
                      ),
                      calendarStyle: CalendarStyle(
                        defaultTextStyle: dayInk,
                        weekendTextStyle: weekendInk,
                        outsideTextStyle: mutedInk,
                        disabledTextStyle: TextStyle(
                          color: Color.lerp(
                            palette.surface,
                            palette.subdued,
                            .66,
                          ),
                        ),
                        todayTextStyle: dayInk.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        selectedTextStyle: TextStyle(
                          color: palette.accentForeground,
                          fontWeight: FontWeight.w700,
                        ),
                        todayDecoration: BoxDecoration(
                          color: AppColors.primaryFor(
                            context,
                          ).withValues(alpha: 0.22),
                          shape: BoxShape.circle,
                        ),
                        selectedDecoration: BoxDecoration(
                          gradient: AppColors.liquidGradientFor(context),
                          shape: BoxShape.circle,
                        ),
                        markerDecoration: BoxDecoration(
                          color: AppColors.primaryFor(context),
                          shape: BoxShape.circle,
                        ),
                        outsideDaysVisible: false,
                      ),
                      calendarBuilders: CalendarBuilders<CalendarMark>(
                        headerTitleBuilder: classic
                            ? null
                            : (context, month) {
                                final monthIndex =
                                    month.year * 12 + month.month;
                                return Row(
                                  children: [
                                    QDoneActionKey(
                                      label: 'Предыдущий месяц',
                                      icon: Icons.chevron_left_rounded,
                                      iconOnly: true,
                                      onPressed:
                                          monthIndex <=
                                              first.year * 12 + first.month
                                          ? null
                                          : () => _stepMonth(-1),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Semantics(
                                        header: true,
                                        child: Text(
                                          _calendarTitle(month, 'ru_RU'),
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    QDoneActionKey(
                                      label: 'Следующий месяц',
                                      icon: Icons.chevron_right_rounded,
                                      iconOnly: true,
                                      onPressed:
                                          monthIndex >=
                                              last.year * 12 + last.month
                                          ? null
                                          : () => _stepMonth(1),
                                    ),
                                  ],
                                );
                              },
                        markerBuilder: (context, day, events) {
                          final markers = events;
                          if (markers.isEmpty) {
                            return null;
                          }
                          return Positioned(
                            bottom: 6,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: markers.map((marker) {
                                return Container(
                                  width: 5,
                                  height: 5,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: marker.colorFor(context),
                                  ),
                                );
                              }).toList(),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  if (rangeState.isLoading)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  const SizedBox(height: 16),
                  _SelectedDayPanel(
                    day: selectedDay,
                    empty: selectedTasks.isEmpty,
                    onAdd: () => TaskFormModal.show(
                      context,
                      ref,
                      initialDate: selectedDay,
                      initialTime: const TimeOfDay(hour: 9, minute: 0),
                    ),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                18,
                14,
                18,
                MediaQuery.paddingOf(context).bottom + 16,
              ),
              sliver: SliverList.builder(
                itemCount: selectedTasks.length,
                itemBuilder: (context, i) {
                  final task = selectedTasks[i];
                  return _CalendarTaskTile(
                    task: task,
                    onDone: () => task.isCompleted
                        ? ref
                              .read(tasksControllerProvider.notifier)
                              .restore(task)
                        : ref
                              .read(tasksControllerProvider.notifier)
                              .complete(task),
                    onDelete: () =>
                        ref.read(tasksControllerProvider.notifier).delete(task),
                    onSnooze: () => ref
                        .read(tasksControllerProvider.notifier)
                        .snooze(task, const Duration(minutes: 15)),
                    onEdit: () => TaskFormModal.show(
                      context,
                      ref,
                      task: task,
                      initialDate: selectedDay,
                      initialTime: const TimeOfDay(hour: 9, minute: 0),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Classic keeps the rounded 0.5.12 control. Both presentations issue the
// very same calendar actions; no duplicate query or eager task projection.
class _CalendarButton extends StatelessWidget {
  const _CalendarButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    this.primary = false,
  });
  final VoidCallback onPressed;
  final IconData icon;
  final String label;
  final bool primary;

  @override
  Widget build(BuildContext context) => context.isClassicQDone
      ? NeonActionButton(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        )
      : QDoneActionKey(
          onPressed: onPressed,
          icon: icon,
          label: label,
          primary: primary,
        );
}

class _CalendarHeader extends StatelessWidget {
  const _CalendarHeader({required this.onToday});

  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final strings = QDoneLocalizations.of(context);
    return _HeadingWithAction(
      heading: QDoneSidebarTitle(
        child: Text(
          strings.text('calendar'),
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
        ),
      ),
      action: _CalendarButton(
        onPressed: onToday,
        icon: Icons.today_rounded,
        label: strings.text('today'),
      ),
    );
  }
}

// Keep short headings and actions on one line when they fit. At large font
// sizes, wrap the whole action instead of breaking Cyrillic words mid-label.
class _HeadingWithAction extends StatelessWidget {
  const _HeadingWithAction({required this.heading, required this.action});

  final Widget heading;
  final Widget action;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    spacing: 16,
    overflowSpacing: 12,
    children: [
      heading,
      IntrinsicWidth(child: action),
    ],
  );
}

class _SelectedDayPanel extends StatelessWidget {
  const _SelectedDayPanel({
    required this.day,
    required this.empty,
    required this.onAdd,
  });
  final DateTime day;
  final bool empty;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _HeadingWithAction(
            heading: Text(
              'День ${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            action: empty
                ? const SizedBox.shrink()
                : _CalendarButton(
                    primary: true,
                    onPressed: onAdd,
                    icon: Icons.add_rounded,
                    label: 'Добавить',
                  ),
          ),
          const SizedBox(height: 12),
          if (empty) _EmptyDay(onAdd: onAdd),
        ],
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'На этот день задач нет',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.subdued(context)),
        ),
        const SizedBox(height: 16),
        _CalendarButton(
          primary: true,
          onPressed: onAdd,
          icon: Icons.add_task_rounded,
          label: 'Запланировать задачу',
        ),
      ],
    );
  }
}

class _CalendarTaskTile extends StatelessWidget {
  const _CalendarTaskTile({
    required this.task,
    required this.onDone,
    required this.onDelete,
    required this.onSnooze,
    required this.onEdit,
  });

  final Task task;
  final VoidCallback onDone;
  final VoidCallback onDelete;
  final VoidCallback onSnooze;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final color = _colorFor(context, task);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: QDoneShape.surface(
        context,
        BoxDecoration(
          color: color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        radius: 20,
        cut: 24,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(_iconFor(task), color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      task.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${task.dueTime.format(context)} - ${task.category.name} - ${task.recurrenceRule.summary}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              _CalendarGlyph(
                tooltip: task.isCompleted ? 'Отменить выполнение' : 'Выполнено',
                onPressed: () => _tapTask(onDone),
                icon: task.isCompleted
                    ? Icons.undo_rounded
                    : Icons.done_rounded,
              ),
              if (!task.isCompletedOccurrenceProjection) ...[
                _CalendarGlyph(
                  tooltip: 'Отложить на 15 минут',
                  onPressed: () => _tapTask(onSnooze),
                  icon: Icons.snooze_rounded,
                ),
                _CalendarGlyph(
                  tooltip: 'Изменить',
                  onPressed: () => _tapTask(onEdit),
                  icon: Icons.edit_rounded,
                ),
                _CalendarGlyph(
                  tooltip: 'Удалить',
                  onPressed: () => _tapTask(onDelete),
                  icon: Icons.delete_outline_rounded,
                  danger: true,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _tapTask(VoidCallback action) {
    // Animate/toggle immediately; do not await an OEM vibration service.
    TaskHaptics.tap();
    action();
  }

  IconData _iconFor(Task task) {
    if (task.status == TaskStatus.completed) {
      return Icons.done_all_rounded;
    }
    if (task.status == TaskStatus.overdue) {
      return Icons.warning_rounded;
    }
    if (task.recurrenceRule.isEnabled) {
      return Icons.repeat_rounded;
    }
    return Icons.circle_rounded;
  }

  Color _colorFor(BuildContext context, Task task) {
    if (task.status == TaskStatus.completed) {
      return AppColors.successFor(context);
    }
    if (task.status == TaskStatus.overdue) {
      return AppColors.warningFor(context);
    }
    if (task.recurrenceRule.isEnabled) {
      return AppColors.secondaryFor(context);
    }
    return AppColors.primaryFor(context);
  }
}

class _CalendarGlyph extends StatelessWidget {
  const _CalendarGlyph({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    this.danger = false,
  });
  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;
  final bool danger;

  @override
  Widget build(BuildContext context) => context.isClassicQDone
      ? NeonIconButton(
          tooltip: tooltip,
          icon: Icon(icon),
          onPressed: onPressed,
          style: danger ? NeonControlStyle.danger : NeonControlStyle.secondary,
          size: 48,
          radius: 16,
        )
      : QDoneActionKey(
          label: tooltip,
          icon: icon,
          onPressed: onPressed,
          iconOnly: true,
          danger: danger,
        );
}

extension on CalendarMark {
  Color colorFor(BuildContext context) => switch (this) {
    CalendarMark.overdue => AppColors.warningFor(context),
    CalendarMark.completed => AppColors.successFor(context),
    CalendarMark.active => AppColors.primaryFor(context),
    CalendarMark.recurring => AppColors.secondaryFor(context),
  };
}

String _calendarTitle(DateTime date, dynamic locale) {
  final formatted = DateFormat.yMMMM(locale as String?).format(date);
  if (formatted.isEmpty) {
    return formatted;
  }
  return formatted[0].toUpperCase() + formatted.substring(1);
}
