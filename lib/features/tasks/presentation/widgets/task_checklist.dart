import 'package:qdone/core/widgets/qdone_close_button.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:uuid/uuid.dart';

Duration _motion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 170);

/// Edit a local draft only. Stable keys keep text, focus and check marks on the
/// right item even if an earlier row disappears.
class TaskChecklistEditor extends StatefulWidget {
  const TaskChecklistEditor({
    super.key,
    required this.items,
    required this.onChanged,
    this.readOnly = false,
    this.validate = false,
  });
  final List<TaskSubtask> items;
  final ValueChanged<List<TaskSubtask>> onChanged;
  final bool readOnly;
  final bool validate;
  @override
  State<TaskChecklistEditor> createState() => _TaskChecklistEditorState();
}

class _TaskChecklistEditorState extends State<TaskChecklistEditor> {
  late List<TaskSubtask> _draft = [...widget.items];
  String? _focusNew;

  void _update(List<TaskSubtask> next, {bool rebuild = true}) {
    if (rebuild) {
      setState(() => _draft = next);
    } else {
      _draft = next; // The TextFormField handles its own typing and caret.
    }
    widget.onChanged(next);
  }

  void _replace(TaskSubtask current, {String? title, bool? done}) {
    _update(
      [
        for (final item in _draft)
          if (item.id == current.id)
            item.copyWith(title: title, done: done)
          else
            item,
      ],
      rebuild:
          title == null ||
          (widget.validate &&
              current.title.trim().isEmpty != title.trim().isEmpty),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_draft.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.readOnly
                  ? 'Нет подзадач.'
                  : 'Разбейте задачу на шаги и отмечайте их по одному.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.subdued(context),
              ),
            ),
          ),
        for (final (index, item) in _draft.indexed)
          if (widget.readOnly)
            _ChecklistRow(key: ValueKey(item.id), item: item, onTap: null)
          else
            Row(
              key: ValueKey(item.id),
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  key: ValueKey('draft-check-${item.id}'),
                  semanticLabel:
                      'Выполнено: ${item.title.isEmpty ? 'шаг ${index + 1}' : item.title}',
                  shape: QDoneShape.adapt(
                    context,
                    monochrome: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    radius: 5,
                    cut: 6,
                  ),
                  value: item.done,
                  onChanged: (value) => _replace(item, done: value ?? false),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: TextFormField(
                      key: ValueKey('draft-title-${item.id}'),
                      initialValue: item.title,
                      autofocus: _focusNew == item.id,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        decoration: item.done
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                      decoration: InputDecoration(
                        errorText: widget.validate && item.title.trim().isEmpty
                            ? 'Введите название подзадачи'
                            : null,
                        labelText: 'Шаг ${index + 1}',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 9,
                        ),
                      ),
                      onChanged: (text) => _replace(item, title: text),
                    ),
                  ),
                ),
                QDoneCloseButton(
                  tooltip: 'Удалить шаг ${index + 1}',
                  iconSize: 19,
                  onPressed: () => _update([
                    for (final s in _draft)
                      if (s.id != item.id) s,
                  ]),
                ),
              ],
            ),
        if (!widget.readOnly)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TaskFormAddAction(
              key: const ValueKey('subtask-add'),
              icon: Icons.playlist_add_rounded,
              label: 'Добавить подзадачу',
              onPressed: () {
                final next = TaskSubtask(id: const Uuid().v4(), title: '');
                _focusNew = next.id;
                _update([..._draft, next]);
              },
            ),
          ),
      ],
    );
  }
}

class TaskChecklistShelf extends StatefulWidget {
  const TaskChecklistShelf({
    super.key,
    required this.items,
    this.expanded = false,
    this.onExpand,
    this.standalone = false,
    this.onChange,
  });
  final List<TaskSubtask> items;
  final bool expanded;
  final VoidCallback? onExpand;
  final bool standalone;
  final Future<void> Function(String, bool)? onChange;
  @override
  State<TaskChecklistShelf> createState() => _TaskChecklistShelfState();
}

class _TaskChecklistShelfState extends State<TaskChecklistShelf> {
  static const _batch = 6;
  var _limit = _batch;
  final _pending = <String>{};

  @override
  void didUpdateWidget(covariant TaskChecklistShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.expanded && !widget.standalone) _limit = _batch;
  }

  Future<void> _toggle(TaskSubtask item) async {
    final onChange = widget.onChange;
    if (onChange == null || _pending.contains(item.id)) return;
    setState(() => _pending.add(item.id));
    try {
      await onChange(item.id, !item.done);
      unawaited(TaskHaptics.tap());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Не удалось изменить подзадачу. Повторите попытку.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pending.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = widget.items.where((step) => step.done).length;
    final size = widget.items.length;
    final open = widget.standalone || widget.expanded;
    final header = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Icon(
            Icons.checklist_rounded,
            size: 19,
            color: AppColors.subdued(context),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text('Подзадачи', style: theme.textTheme.labelLarge)),
          const SizedBox(width: 4),
          Text(
            '$done/$size',
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppColors.subdued(context),
            ),
          ),
          if (!widget.standalone) ...[
            const SizedBox(width: 5),
            AnimatedRotation(
              turns: open ? .5 : 0,
              duration: _motion(context),
              child: const Icon(Icons.expand_more_rounded, size: 18),
            ),
          ],
        ],
      ),
    );
    // A zero-duration RenderAnimatedSize can mark itself dirty during layout.
    // In reduced-motion mode lay out the same rows directly instead.
    final list = !open
        ? const SizedBox(width: double.infinity)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in widget.items.take(_limit))
                _ChecklistRow(
                  key: ValueKey(item.id),
                  item: item,
                  onTap: widget.onChange == null || _pending.contains(item.id)
                      ? null
                      : () => _toggle(item),
                ),
              if (_limit < size)
                TextButton(
                  onPressed: () => setState(() => _limit += _batch),
                  child: Text(
                    'Показать ещё ${(size - _limit).clamp(1, _batch)}',
                  ),
                ),
              const SizedBox(height: 7),
            ],
          );
    return Padding(
      padding: widget.standalone
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(13, 0, 13, 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: widget.standalone
              ? null
              : Border(top: BorderSide(color: AppColors.line(context))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: widget.standalone,
              button: widget.standalone ? null : true,
              expanded: widget.standalone ? null : open,
              label: 'Подзадачи: выполнено $done из $size',
              onTap: widget.standalone ? null : widget.onExpand,
              child: ExcludeSemantics(
                child: widget.standalone
                    ? header
                    : Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('subtask-shelf'),
                          onTap: widget.onExpand,
                          customBorder: QDoneShape.adapt(
                            context,
                            monochrome: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            radius: 11,
                            cut: 13,
                          ),
                          child: header,
                        ),
                      ),
              ),
            ),
            if (MediaQuery.disableAnimationsOf(context))
              list
            else
              ClipRect(
                child: AnimatedSize(
                  duration: _motion(context),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: list,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({super.key, required this.item, required this.onTap});
  final TaskSubtask item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.foreground(context);
    final muted = AppColors.subdued(context);
    final textStyle =
        Theme.of(context).textTheme.bodyMedium?.copyWith(
          height: 1.32,
          color: item.done ? muted : color,
        ) ??
        TextStyle(color: color);
    return Semantics(
      label: item.title,
      checked: item.done,
      enabled: onTap != null,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('subtask-toggle-${item.id}'),
            onTap: onTap,
            customBorder: QDoneShape.adapt(
              context,
              monochrome: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              radius: 11,
              cut: 13,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: _motion(context),
                      width: 21,
                      height: 21,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: item.done ? color : muted),
                        color: item.done ? color : Colors.transparent,
                      ),
                      child: AnimatedScale(
                        scale: item.done ? 1 : 0,
                        duration: _motion(context),
                        child: Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: AppColors.surface(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: item.done ? 1.0 : 0.0,
                          end: item.done ? 1.0 : 0.0,
                        ),
                        duration: _motion(context),
                        curve: Curves.easeOutCubic,
                        builder: (context, amount, child) => Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [
                            Text(item.title, style: textStyle),
                            if (amount > 0)
                              ClipRect(
                                clipper: _StrikeClip(
                                  amount,
                                  Directionality.of(context),
                                ),
                                child: Text(
                                  item.title,
                                  style: textStyle.copyWith(
                                    color: Colors.transparent,
                                    decoration: TextDecoration.lineThrough,
                                    decorationColor: muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reveals the strike on the actual wrapped glyph runs, rather than drawing a
/// horizontal bar across the full card or using a second semantics node.
class _StrikeClip extends CustomClipper<Rect> {
  const _StrikeClip(this.amount, this.direction);
  final double amount;
  final TextDirection direction;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    direction == TextDirection.ltr ? 0 : size.width * (1 - amount),
    0,
    size.width * amount,
    size.height,
  );
  @override
  bool shouldReclip(_StrikeClip old) =>
      amount != old.amount || direction != old.direction;
}
