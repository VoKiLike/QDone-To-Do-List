import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/widgets/qdone_modal_presenter.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

/// Edits chat data only; never invokes the task repository.
Future<TaskSuggestion?> editChatDraft(
  BuildContext context,
  TaskSuggestion draft,
) => QDoneModalPresenter.showSheet<TaskSuggestion>(
  context: context,
  builder: (_) => _DraftSheet(draft: draft),
);

class _DraftSheet extends StatefulWidget {
  const _DraftSheet({required this.draft});
  final TaskSuggestion draft;
  @override
  State<_DraftSheet> createState() => _DraftSheetState();
}

class _DraftSheetState extends State<_DraftSheet> {
  late final _title = TextEditingController(text: widget.draft.title);
  late final _notes = TextEditingController(text: widget.draft.notes);
  late final _steps = TextEditingController(
    text: widget.draft.checklist.join('\n'),
  );
  late DateTime? _due = widget.draft.localDue;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _steps.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final initial = _due ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 100),
      lastDate: DateTime(initial.year + 100),
    );
    if (date == null || !mounted) return;
    final time = await showTaskTimePicker(
      context,
      TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final value = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (value.hour != time.hour || value.minute != time.minute) {
      setState(() => _error = 'В этот день такого местного времени нет.');
      return;
    }
    setState(() {
      _due = value;
      _error = null;
    });
  }

  void _save() {
    try {
      final result = TaskSuggestion(
        title: _title.text,
        keeper: widget.draft.keeper?.next(),
        notes: _notes.text,
        localDue: _due,
        checklist: _steps.text
            .split('\n')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty),
      );
      Navigator.pop(context, result);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final fmt = MaterialLocalizations.of(context);
    return Material(
      color: t.surface,
      shape: QDoneShape.of(context, radius: 22),
      child: SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Правка черновика',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Отменить правку',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('assistant-edit-title'),
              controller: _title,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Название',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 3,
              minLines: 1,
              maxLength: TaskSuggestion.maxInputLength,
              decoration: const InputDecoration(
                labelText: 'Описание',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _steps,
              minLines: 2,
              maxLines: 5,
              maxLength: 4800,
              decoration: const InputDecoration(
                labelText: 'Подзадачи',
                helperText: 'Каждая с новой строки',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _pickDue,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    _due == null
                        ? 'Указать дату и время'
                        : '${fmt.formatShortDate(_due!)} · ${fmt.formatTimeOfDay(TimeOfDay.fromDateTime(_due!), alwaysUse24HourFormat: true)}',
                  ),
                ),
                if (_due != null)
                  IconButton(
                    tooltip: 'Убрать срок',
                    onPressed: () => setState(() => _due = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: t.warning)),
              ),
            QDoneActionKey(
              label: 'Сохранить черновик',
              icon: Icons.done_rounded,
              primary: true,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
