import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

class KeeperReview {
  const KeeperReview({
    this.date,
    this.time,
    this.priority,
    this.category,
    this.repeat,
    this.minutes,
  });
  final DateTime? date;
  final TimeOfDay? time;
  final TaskPriority? priority;
  final String? category;
  final RecurrenceType? repeat;
  final int? minutes;
}

/// No implicit clock or timezone conversions. For a schedule the user chooses
/// *both* calendar date and clock; uncertain extra fields cannot skip review.
Future<KeeperReview?> reviewKeeper(
  BuildContext context,
  KeeperFields fields,
) async {
  final v = fields.values;
  DateTime? date;
  TimeOfDay? time;
  TaskPriority? priority;
  RecurrenceType? repeat;
  int? minutes;
  String? category;
  bool reviewed = false;
  final schedule = v.containsKey('DATE') || v.containsKey('TIME');
  final now = DateTime.now();
  DateTime suggestDate() {
    final s = v['DATE']?.toLowerCase().trim();
    if (s == 'завтра') return DateTime(now.year, now.month, now.day + 1);
    if (s == 'послезавтра') return DateTime(now.year, now.month, now.day + 2);
    return now;
  }

  TimeOfDay suggestTime() {
    final m = RegExp(
      r'^(?:в\s+)?([01]?\d|2[0-3]):([0-5]\d)$',
    ).firstMatch(v['TIME']?.trim() ?? '');
    return m == null
        ? TimeOfDay.fromDateTime(now)
        : TimeOfDay(hour: int.parse(m[1]!), minute: int.parse(m[2]!));
  }

  return showDialog<KeeperReview>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        bool ready =
            (!schedule || (date != null && time != null)) &&
            (!v.containsKey('PRIORITY') || priority != null) &&
            (!v.containsKey('CATEGORY') || category != null) &&
            (!v.containsKey('REPEAT') || repeat != null) &&
            (!v.containsKey('REMINDER') || minutes != null) &&
            reviewed;
        return AlertDialog(
          shape: QDoneShape.of(ctx, radius: 24, cut: 26),
          title: const Text('Сверим с вашей записью'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('«${fields.source}»'),
              const SizedBox(height: 8),
              for (final e in v.entries)
                Text('${KeeperFields.labels[e.key]}: ${e.value}'),
              if (schedule && !v.containsKey('TIME'))
                const Text(
                  'В записи указана дата без времени. Для задачи QDone нужны оба: выберите подходящее время сами.',
                ),
              if (schedule && !v.containsKey('DATE'))
                const Text(
                  'Время без даты: укажите, в какой день нужна задача.',
                ),
              if (!schedule)
                const Text(
                  'Срок не распознан. В форме будет предложено стандартное время QDone; измените его перед сохранением.',
                ),
              if (schedule) ...[
                TextButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    date == null
                        ? 'Выбрать точную дату'
                        : MaterialLocalizations.of(ctx).formatMediumDate(date!),
                  ),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: date ?? suggestDate(),
                      firstDate: DateTime(now.year - 20),
                      lastDate: DateTime(now.year + 100),
                    );
                    if (d != null && ctx.mounted) {
                      set(() {
                        date = d;
                        reviewed = false;
                      });
                    }
                  },
                ),
                TextButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    time == null ? 'Выбрать точное время' : time!.format(ctx),
                  ),
                  onPressed: () async {
                    final t = await showTimePicker(
                      context: ctx,
                      initialTime: time ?? suggestTime(),
                    );
                    if (t != null && ctx.mounted) {
                      set(() {
                        time = t;
                        reviewed = false;
                      });
                    }
                  },
                ),
              ],
              if (v.containsKey('PRIORITY'))
                _KeeperChoice<TaskPriority>(
                  title: 'Выберите приоритет',
                  value: priority,
                  choices: TaskPriority.values,
                  label: (p) => p.label,
                  pick: (p) => set(() {
                    priority = p;
                    reviewed = false;
                  }),
                ),
              if (v.containsKey('CATEGORY'))
                _KeeperChoice<String>(
                  title: 'Выберите категорию',
                  value: category,
                  choices: {'Личное', 'Работа', 'Учеба', v['CATEGORY']!},
                  label: (s) => s,
                  pick: (s) => set(() {
                    category = s;
                    reviewed = false;
                  }),
                ),
              if (v.containsKey('REPEAT'))
                _KeeperChoice<RecurrenceType>(
                  title: 'Выберите повтор',
                  value: repeat,
                  choices: RecurrenceType.values,
                  label: (p) => p == RecurrenceType.custom
                      ? 'Настроить в форме'
                      : p.label,
                  pick: (p) => set(() {
                    repeat = p;
                    reviewed = false;
                  }),
                ),
              if (v.containsKey('REMINDER'))
                _KeeperChoice<int>(
                  title: 'Выберите напоминание',
                  value: minutes,
                  choices: const [-1, 0, 5, 10, 15, 20, 30, 60, 120, 1440],
                  label: (m) => m < 0
                      ? 'Не напоминать'
                      : m == 0
                      ? 'В момент задачи'
                      : 'За $m мин.',
                  pick: (m) => set(() {
                    minutes = m;
                    reviewed = false;
                  }),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: reviewed,
                title: const Text(
                  'Сверил параметры. Остальное проверю в форме.',
                ),
                onChanged: (x) => set(() => reviewed = x ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Назад'),
            ),
            FilledButton(
              onPressed: !ready
                  ? null
                  : () => Navigator.pop(
                      ctx,
                      KeeperReview(
                        date: date,
                        time: time,
                        priority: priority,
                        category: category,
                        repeat: repeat,
                        minutes: minutes,
                      ),
                    ),
              child: const Text('Открыть форму'),
            ),
          ],
        );
      },
    ),
  );
}

class _KeeperChoice<T extends Object> extends StatelessWidget {
  const _KeeperChoice({
    required this.title,
    required this.value,
    required this.choices,
    required this.label,
    required this.pick,
  });
  final String title;
  final T? value;
  final Iterable<T> choices;
  final String Function(T) label;
  final ValueChanged<T> pick;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          shape: QDoneShape.of(context, radius: 16, cut: 18),
          alignment: AlignmentDirectional.centerStart,
        ),
        icon: const Icon(Icons.tune, size: 18),
        label: Text(value == null ? title : label(value!)),
        onPressed: () async {
          final selected = await showModalBottomSheet<T>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            shape: QDoneShape.of(context, radius: 24, cut: 26),
            builder: (sheet) => ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    title,
                    style: Theme.of(sheet).textTheme.titleMedium,
                  ),
                ),
                for (final item in choices)
                  ListTile(
                    title: Text(label(item)),
                    selected: item == value,
                    trailing: item == value ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(sheet, item),
                  ),
              ],
            ),
          );
          if (context.mounted && selected != null) pick(selected);
        },
      ),
    );
  }
}
