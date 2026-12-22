import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:flutter/services.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_surface.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';

class TaskFormPickerButton extends StatelessWidget {
  const TaskFormPickerButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final shape = QDoneShape.adapt(
      context,
      monochrome: taskControlShape,
      radius: 13,
      cut: 15,
    );
    return Semantics(
      button: true,
      label: hint,
      child: QDoneTapFeedback(
        customBorder: shape,
        onTap: () {
          TaskHaptics.tap();
          onTap();
        },
        builder: (context, pressed) => AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 110),
          decoration: ShapeDecoration(
            color: pressed
                ? Color.alphaBlend(
                    t.primary.withValues(alpha: .18),
                    t.mutedSurface,
                  )
                : t.mutedSurface,
            shape: shape.copyWith(
              side: BorderSide(
                color: pressed ? t.primary : t.line.withValues(alpha: .55),
              ),
            ),
          ),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: t.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One native adjustable control (touch, keyboard and TalkBack). With divisions
/// Flutter eases the thumb between stops; no ticker runs when untouched.
class TaskFormScale<T> extends StatelessWidget {
  const TaskFormScale({
    super.key,
    required this.label,
    required this.value,
    required this.values,
    required this.itemLabel,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> values;
  final String Function(T value) itemLabel;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final text = Theme.of(context).textTheme;
    final index = values.indexOf(value);
    final priority = value is TaskPriority;
    final colors = t.isLight
        ? const [Color(0xff117844), Color(0xff916400), Color(0xffbd333d)]
        : const [Color(0xff56d694), Color(0xffffd247), Color(0xffff8289)];
    final activeColor = priority ? colors[index] : t.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(label, style: text.titleSmall),
            Text(
              itemLabel(value),
              style: text.labelLarge?.copyWith(
                color: activeColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        Semantics(
          label: label,
          child: SizedBox(
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (priority)
                  PositionedDirectional(
                    start: 24,
                    end: 24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        gradient: LinearGradient(
                          colors: colors,
                          begin: AlignmentDirectional.centerStart,
                          end: AlignmentDirectional.centerEnd,
                        ),
                      ),
                      child: const SizedBox(height: 4),
                    ),
                  ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: priority ? Colors.transparent : t.primary,
                    inactiveTrackColor: priority ? Colors.transparent : t.line,
                    thumbColor: activeColor,
                    activeTickMarkColor: t.canvas,
                    inactiveTickMarkColor: t.foreground,
                    overlayColor: activeColor.withValues(alpha: .10),
                    thumbShape: _RailHandle(
                      t.isLight ? t.accentForeground : t.canvas,
                      angular: QDoneShape.isAngular(context),
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 21,
                    ),
                  ),
                  child: Slider(
                    key: ValueKey('scale-$label'),
                    value: index.toDouble(),
                    max: (values.length - 1).toDouble(),
                    divisions: values.length - 1,
                    semanticFormatterCallback: (v) =>
                        itemLabel(values[v.round()]),
                    onChanged: (v) {
                      final next = values[v.round()];
                      if (value != next) {
                        HapticFeedback.selectionClick();
                        onChanged(next);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Shares the create-key contour in the color palettes, at slider scale.
/// The existing slider owns press feedback; there is no extra ticker.
class _RailHandle extends SliderComponentShape {
  const _RailHandle(this.notchInk, {required this.angular});
  final Color notchInk;
  final bool angular;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(18, 22);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final w = 8.0 + activationAnimation.value;
    final h = 10.0 + activationAnimation.value;
    final x = center.dx, y = center.dy;
    final path = angular
        ? (Path()
            ..moveTo(x - w, y - h)
            ..lineTo(x + w - 4, y - h)
            ..lineTo(x + w, y - h + 4)
            ..lineTo(x + w, y + h)
            ..lineTo(x - w, y + h)
            ..close())
        : QDoneShape.path(
            Rect.fromCenter(center: center, width: w * 2, height: h * 2),
            radius: 5.5,
            cut: 5.5,
            textDirection: textDirection,
          );
    canvas.drawPath(path, Paint()..color = sliderTheme.thumbColor!);
    canvas.drawLine(
      Offset(x, y - 4),
      Offset(x, y + 4),
      Paint()
        ..color = notchInk
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
  }
}

class TaskFormCategorySelector extends StatelessWidget {
  const TaskFormCategorySelector({
    super.key,
    required this.selected,
    required this.customEnabled,
    required this.customController,
    required this.onPresetSelected,
    required this.onCustomSelected,
    required this.onCustomChanged,
  });
  final TaskCategory selected;
  final bool customEnabled;
  final TextEditingController customController;
  final ValueChanged<TaskCategory> onPresetSelected;
  final VoidCallback onCustomSelected;
  final ValueChanged<String> onCustomChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaskFormSelect<String>(
          key: const ValueKey('task-category'),
          title: 'Категория',
          icon: Icons.category_outlined,
          value: customEnabled ? 'custom' : selected.id,
          options: [...TaskFormCategories.presets.map((p) => p.id), 'custom'],
          label: (id) => id == 'custom'
              ? 'Своя категория'
              : TaskFormCategories.presets.firstWhere((p) => p.id == id).name,
          onChanged: (id) => id == 'custom'
              ? onCustomSelected()
              : onPresetSelected(
                  TaskFormCategories.presets.firstWhere((p) => p.id == id),
                ),
        ),
        if (customEnabled)
          TextField(
            controller: customController,
            onChanged: onCustomChanged,
            decoration: const InputDecoration(labelText: 'Название категории'),
          ),
      ],
    );
  }
}

class TaskFormMultipleTimesEditor extends StatelessWidget {
  const TaskFormMultipleTimesEditor({
    super.key,
    required this.times,
    required this.onAdd,
    required this.onRemove,
  });
  final List<TimeOfDay> times;
  final VoidCallback onAdd;
  final ValueChanged<TimeOfDay> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (times.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final time in times)
                InputChip(
                  label: Text(time.format(context)),
                  shape: QDoneShape.isAngular(context)
                      ? null
                      : QDoneShape.of(context, radius: 10, cut: 12),
                  onDeleted: () => onRemove(time),
                  deleteButtonTooltipMessage:
                      'Убрать время ${time.format(context)}',
                ),
            ],
          ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.more_time_rounded),
          label: const Text('Добавить время повтора'),
        ),
      ],
    );
  }
}

/// Single tap for common lead times; custom numeric entry never requires
/// stepping through 60 one-minute increments. A real route isolates draft input.
class TaskFormOffset extends StatelessWidget {
  const TaskFormOffset({
    super.key,
    required this.minutes,
    required this.onChanged,
  });
  final int minutes;
  final ValueChanged<int> onChanged;

  static String label(int minutes) {
    if (minutes == 0) return 'В срок';
    if (minutes % 1440 == 0) return 'За ${minutes ~/ 1440} дн.';
    if (minutes % 60 == 0) return 'За ${minutes ~/ 60} ч.';
    return 'За $minutes мин.';
  }

  @override
  Widget build(BuildContext context) {
    const presets = [0, 5, 15, 60, 1440];
    final custom = !presets.contains(minutes);
    return Wrap(
      spacing: 7,
      runSpacing: 2,
      children: [
        for (final item in presets)
          _Choice(
            label: label(item),
            selected: minutes == item,
            onTap: () => onChanged(item),
          ),
        _Choice(
          label: custom ? label(minutes) : 'Свой интервал',
          selected: custom,
          onTap: () async {
            final result = await showDialog<int>(
              context: context,
              builder: (_) => _OffsetDialog(minutes: minutes),
            );
            if (context.mounted && result != null) onChanged(result);
          },
        ),
      ],
    );
  }
}

class _OffsetDialog extends StatefulWidget {
  const _OffsetDialog({required this.minutes});
  final int minutes;
  @override
  State<_OffsetDialog> createState() => _OffsetDialogState();
}

class _OffsetDialogState extends State<_OffsetDialog> {
  late final TextEditingController _controller;
  late int _unit;
  String? _error;

  @override
  void initState() {
    super.initState();
    _unit = widget.minutes > 0 && widget.minutes % 1440 == 0
        ? 1440
        : widget.minutes > 0 && widget.minutes % 60 == 0
        ? 60
        : 1;
    _controller = TextEditingController(text: '${widget.minutes ~/ _unit}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final n = int.tryParse(_controller.text);
    if (n == null || n < 0 || n * _unit > 525600) {
      setState(() => _error = 'Введите интервал от 0 до 365 дней.');
      return;
    }
    Navigator.pop(context, n * _unit);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Когда напомнить?'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            labelText: 'За сколько до срока',
            errorText: _error,
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          children: [
            for (final (unit, name) in [
              (1, 'Минуты'),
              (60, 'Часы'),
              (1440, 'Дни'),
            ])
              _Choice(
                selected: _unit == unit,
                label: name,
                onTap: () => setState(() {
                  _unit = unit;
                  _error = null;
                }),
              ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(onPressed: _save, child: const Text('Готово')),
    ],
  );
}

class TaskFormIntervalEditor extends StatelessWidget {
  const TaskFormIntervalEditor({
    super.key,
    required this.value,
    required this.unit,
    required this.onValueChanged,
    required this.onUnitChanged,
  });
  final int value;
  final RecurrenceIntervalUnit unit;
  final ValueChanged<int> onValueChanged;
  final ValueChanged<RecurrenceIntervalUnit> onUnitChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        key: const ValueKey('repeat-interval'),
        initialValue: '$value',
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        validator: (s) =>
            (int.tryParse(s ?? '') ?? 0) < 1 ? 'От 1 до 999' : null,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: const InputDecoration(labelText: 'Интервал повтора'),
        onChanged: (s) => onValueChanged(int.tryParse(s) ?? 0),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        children: [
          for (final item in RecurrenceIntervalUnit.values)
            _Choice(
              selected: unit == item,
              label: item.label,
              onTap: () => onUnitChanged(item),
            ),
        ],
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: t.primary,
      backgroundColor: t.elevatedSurface,
      side: BorderSide(color: selected ? t.primary : t.line),
      shape: QDoneShape.adapt(
        context,
        monochrome: taskControlShape,
        radius: 11,
        cut: 13,
      ),
      labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: selected
            ? (t.isLight ? t.accentForeground : t.canvas)
            : t.foreground,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}

class TaskFormCategories {
  const TaskFormCategories._();
  static const personal = TaskCategory(
    id: 'personal',
    name: 'Личное',
    colorValue: 0xFF8B5CF6,
  );
  static const work = TaskCategory(
    id: 'work',
    name: 'Работа',
    colorValue: 0xFF38BDF8,
  );
  static const study = TaskCategory(
    id: 'learning',
    name: 'Учеба',
    colorValue: 0xFFA78BFA,
  );
  static const presets = <TaskCategory>[personal, work, study];
  static bool isPreset(TaskCategory category) =>
      presets.any((p) => p.id == category.id);
}
