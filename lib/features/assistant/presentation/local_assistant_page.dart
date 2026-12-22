import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:uuid/uuid.dart';

/// Null until an actual on-device model has been installed and initialized.
final localDraftModelProvider = Provider<OnDeviceDraftModel?>((_) => null);

class LocalAssistantPage extends ConsumerWidget {
  const LocalAssistantPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AssistantWorkspace(
      model: ref.watch(localDraftModelProvider),
      onBack: () => context.canPop() ? context.pop() : context.go('/menu'),
      onReview: (draft) async {
        var saved = false;
        final due = draft.localDue;
        await TaskFormModal.show(
          context,
          ref,
          initialTitle: draft.title,
          initialDescription: draft.notes,
          initialDate: due,
          initialTime: due == null ? null : TimeOfDay.fromDateTime(due),
          initialSubtasks: [
            for (final title in draft.checklist)
              TaskSubtask(id: const Uuid().v4(), title: title),
          ],
          onSaved: () => saved = true,
        );
        return saved;
      },
    );
  }
}

/// Can be exercised without SQLite or notification privileges. No task
/// repository is handed to the workspace or to the draft model.
class AssistantWorkspace extends StatefulWidget {
  const AssistantWorkspace({
    super.key,
    this.model,
    required this.onReview,
    required this.onBack,
    this.clock = DateTime.now,
  });
  final OnDeviceDraftModel? model;
  final Future<bool> Function(TaskSuggestion) onReview;
  final VoidCallback onBack;
  final DateTime Function() clock;

  @override
  State<AssistantWorkspace> createState() => _AssistantWorkspaceState();
}

class _AssistantWorkspaceState extends State<AssistantWorkspace> {
  static const _sample =
      'Завтра 09:30 — подготовить урок\n- Выбрать тему\n- Собрать материалы';
  final _text = TextEditingController();
  bool _hasInput = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed(String value) {
    final hasInput = value.trim().isNotEmpty;
    if (_hasInput != hasInput || _error != null) {
      setState(() {
        _hasInput = hasInput;
        _error = null;
      });
    }
  }

  void _example() {
    if (_busy || _text.text.trim().isNotEmpty) return;
    _text.value = const TextEditingValue(
      text: _sample,
      selection: TextSelection.collapsed(offset: _sample.length),
    );
    _changed(_sample);
  }

  Future<void> _review() async {
    if (_busy || !_hasInput) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final raw = _text.text;
      final now = widget.clock().toLocal();
      final model = widget.model;
      final draft = model == null
          ? const TemplateDraftEngine().prepare(raw, localNow: now)
          : await model.suggest(raw, localNow: now);
      if (!mounted ||
          !TickerMode.of(context) ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        return;
      }
      final saved = await widget.onReview(draft);
      if (mounted && saved) {
        _text.clear();
        _hasInput = false;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Задача добавлена в план')),
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Не удалось открыть черновик. Ваша запись осталась здесь.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final model = widget.model;
    final shape = QDoneShape.of(
      context,
      radius: 22,
      cut: 23,
      side: BorderSide(color: t.line),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          20,
          10,
          20,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Меню'),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Локальный помощник',
            style: type.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Запишите задачу и её шаги. Перед сохранением можно изменить каждое поле.',
            style: type.bodyLarge?.copyWith(color: t.subdued),
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.memory_rounded, color: t.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model == null
                          ? 'ИИ-модель не установлена'
                          : model.displayName,
                      style: type.titleSmall?.copyWith(
                        color: t.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      model == null
                          ? 'Сейчас доступна быстрая запись по шаблону. Интернет для неё не нужен.'
                          : 'Обработка на этом устройстве. Проверьте предложенные поля.',
                      style: type.bodyMedium?.copyWith(color: t.subdued),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Material(
            color: t.elevatedSurface,
            shape: shape,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Быстрая запись',
                    style: type.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Первая строка станет названием, строки с «- » — подзадачами. Остальное попадёт в описание.',
                    style: type.bodyMedium?.copyWith(color: t.subdued),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('assistant-note'),
                    controller: _text,
                    readOnly: _busy,
                    maxLength: TaskSuggestion.maxInputLength,
                    minLines: 3,
                    maxLines: 8,
                    keyboardType: TextInputType.multiline,
                    onChanged: _changed,
                    decoration: InputDecoration(
                      labelText: 'Ваша запись',
                      alignLabelWithHint: true,
                      hintText:
                          'Завтра 09:30 — подготовить урок\n- Выбрать тему',
                      counterText: '',
                      errorText: _error,
                      errorMaxLines: 4,
                    ),
                  ),
                  if (!_hasInput)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: _example,
                        icon: const Icon(Icons.short_text_rounded),
                        label: const Text('Вставить пример'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('assistant-review'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      shape: QDoneShape.of(context, radius: 17, cut: 18),
                    ),
                    onPressed: !_hasInput || _busy ? null : _review,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Открыть черновик'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Без срока в первой строке форму откроем с обычным временем по умолчанию. Задача появится в списке только после сохранения.',
            style: type.bodySmall?.copyWith(color: t.subdued),
          ),
        ],
      ),
    );
  }
}
