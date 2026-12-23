import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/tasks/presentation/utils/task_haptics.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_surface.dart';

/// One short entrance cue, then ordinary themed press/focus feedback.
class TaskFormAddAction extends StatelessWidget {
  const TaskFormAddAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    if (!context.isClassicQDone) {
      return QDoneActionKey(
        inviteOnMount: true,
        label: label,
        icon: icon,
        onPressed: () {
          TaskHaptics.tap();
          onPressed();
        },
      );
    }
    return OutlinedButton.icon(
      onPressed: () {
        TaskHaptics.tap();
        onPressed();
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.primary,
        backgroundColor: t.primary.withValues(alpha: .06),
        overlayColor: t.primary,
        side: BorderSide(color: t.primary.withValues(alpha: .58)),
        shape: QDoneShape.adapt(
          context,
          monochrome: taskControlShape,
          radius: 15,
          cut: 17,
        ),
      ),
      icon: TweenAnimationBuilder<double>(
        tween: Tween(begin: .78, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Icon(icon, size: 19),
      ),
      label: Text(label),
    );
  }
}

/// Explicit checkmark, shape and label: selection never depends on color.
class TaskFormSelect<T extends Object> extends StatelessWidget {
  const TaskFormSelect({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
    required this.icon,
  });
  final String title;
  final T value;
  final List<T> options;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final shape = QDoneShape.adapt(
      context,
      monochrome: taskControlShape,
      radius: 14,
      cut: 17,
    );
    return Material(
      color: t.mutedSurface,
      shape: shape,
      child: ListTile(
        shape: shape,
        leading: Icon(icon, color: t.primary),
        title: Text(title, style: Theme.of(context).textTheme.labelMedium),
        subtitle: Text(
          label(value),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        trailing: const Icon(Icons.expand_more_rounded),
        onTap: () async {
          TaskHaptics.tap();
          final choice = await showModalBottomSheet<T>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: t.surface,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            builder: (sheet) => SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheet).height * .78,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        child: Text(
                          title,
                          style: Theme.of(sheet).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    for (final option in options)
                      ListTile(
                        shape: shape,
                        selected: value == option,
                        selectedColor: t.foreground,
                        selectedTileColor: t.mutedSurface,
                        title: Text(label(option)),
                        trailing: value == option
                            ? Icon(Icons.check_rounded, color: t.primary)
                            : null,
                        onTap: () => Navigator.pop(sheet, option),
                      ),
                  ],
                ),
              ),
            ),
          );
          if (context.mounted && choice != null) onChanged(choice);
        },
      ),
    );
  }
}

/// Keep Flutter's localized dial and input validation, but don't depend on a
/// second tap after switching modes. Work only with this dialog's public
/// editable controls; no global keyboard or focus listeners.
Future<TimeOfDay?> showTaskTimePicker(BuildContext context, TimeOfDay initial) {
  final scope = GlobalKey();
  List<EditableTextState> fields() {
    final result = <EditableTextState>[];
    void collect(Element e) {
      if (e is StatefulElement && e.state is EditableTextState) {
        result.add(e.state as EditableTextState);
      } else {
        e.visitChildren(collect);
      }
    }

    final root = scope.currentContext;
    if (root is Element && root.mounted) root.visitChildren(collect);
    return result;
  }

  void select(EditableTextState field) {
    final c = field.widget.controller;
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  return showTimePicker(
    context: context,
    useRootNavigator: false,
    initialTime: initial,
    onEntryModeChanged: (mode) {
      if (mode != TimePickerEntryMode.input) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final edits = fields();
        if (edits.isEmpty) return;
        final first = edits.first;
        first.requestKeyboard();
        select(first);
      });
    },
    builder: (_, child) => Listener(
      key: scope,
      onPointerUp: (event) {
        // A single deliberate tap in either time box replaces its two digits.
        // Other gestures, the dial, and assistive keyboard navigation are untouched.
        for (final field in fields()) {
          final box = field.context.findRenderObject();
          if (box is! RenderBox ||
              !box.hasSize ||
              !(Offset.zero & box.size).contains(
                box.globalToLocal(event.position),
              )) {
            continue;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (field.mounted && field.widget.focusNode.hasFocus) select(field);
          });
          break;
        }
      },
      child: child!,
    ),
  );
}
