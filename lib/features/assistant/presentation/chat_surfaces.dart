import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';

const assistantSamples = [
  (
    Icons.menu_book_outlined,
    'Подготовить урок',
    'Завтра 09:30 — подготовить урок\n- Выбрать тему\n- Собрать материалы',
  ),
  (
    Icons.shopping_bag_outlined,
    'Список покупок',
    'Купить продукты\n- Хлеб\n- Яблоки\n- Чай',
  ),
  (
    Icons.schedule_rounded,
    'Задать время',
    'Сегодня 18:00 — позвонить в мастерскую',
  ),
];

class ChatWelcome extends StatelessWidget {
  const ChatWelcome({
    super.key,
    required this.onSample,
    required this.hasModel,
    this.topInset = 0,
  });
  final ValueChanged<String> onSample;
  final bool hasModel;
  final double topInset;
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, topInset + 18, 20, 20),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Material(
            color: t.mutedSurface,
            shape: QDoneShape.of(
              context,
              radius: 14,
              cut: 16,
              side: BorderSide(color: t.line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Icon(Icons.forum_outlined, color: t.foreground, size: 27),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Что у вас в планах?',
          style: type.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -.65,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          hasModel
              ? 'Обсудите планы или попросите составить задачу.'
              : 'Пока модель не установлена, работает шаблон: первая строка станет задачей, строки с «- » — подзадачами.',
          style: type.bodyMedium?.copyWith(height: 1.45, color: t.subdued),
        ),
        const SizedBox(height: 17),
        for (final (icon, label, note) in assistantSamples)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Material(
              color: t.surface.withValues(alpha: .92),
              shape: QDoneShape.of(
                context,
                radius: 16,
                cut: 14,
                side: BorderSide(color: t.line.withValues(alpha: .48)),
              ),
              child: InkWell(
                customBorder: QDoneShape.of(context, radius: 16, cut: 14),
                onTap: () => onSample(note),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 49),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 19, color: t.primary),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            label,
                            style: type.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.north_west_rounded,
                          size: 17,
                          color: t.subdued,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ChatTurnTile extends StatelessWidget {
  const ChatTurnTile({
    super.key,
    required this.turn,
    required this.onEdit,
    required this.onReview,
    required this.onRestore,
    this.onDiscard,
    required this.latest,
    this.current = true,
  });
  final ChatTurn turn;
  final VoidCallback? onEdit, onReview, onRestore, onDiscard;
  final bool latest, current;
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final draft = turn.draft;
    final due = draft?.localDue;
    final l10n = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FractionallySizedBox(
            widthFactor: .88,
            alignment: AlignmentDirectional.centerEnd,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Semantics(
                label: 'Вы',
                child: Material(
                  color: Color.alphaBlend(
                    t.primary.withValues(alpha: .09),
                    t.elevatedSurface,
                  ),
                  shape: QDoneShape.of(context, radius: 22, cut: 18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    child: Text(
                      turn.input,
                      style: type.bodyMedium?.copyWith(height: 1.4),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 13),
        if (turn.kind == ChatTurnKind.pending)
          Semantics(
            liveRegion: true,
            child: Text(
              'Готовлю ответ…',
              style: type.bodyMedium?.copyWith(color: t.subdued),
            ),
          )
        else if (turn.kind == ChatTurnKind.stopped ||
            turn.kind == ChatTurnKind.failed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  turn.kind == ChatTurnKind.stopped
                      ? 'Ответ остановлен.'
                      : turn.answer,
                  style: type.bodyMedium?.copyWith(color: t.foreground),
                ),
              ),
              TextButton.icon(
                onPressed: onRestore,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Вернуть во ввод'),
              ),
            ],
          )
        else ...[
          if (turn.answer.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text(
                turn.answer,
                style: type.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
          if (draft != null)
            Material(
              color: t.surface,
              shape: QDoneShape.of(
                context,
                radius: 22,
                cut: 24,
                side: BorderSide(color: t.line.withValues(alpha: .8)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          turn.saved
                              ? Icons.check_circle_outline
                              : Icons.edit_note_rounded,
                          color: t.primary,
                          size: 19,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            turn.saved
                                ? 'Добавлено в план'
                                : turn.discarded
                                ? 'Черновик отброшен'
                                : draft.keeper != null && !current
                                ? 'Старая версия карточки'
                                : 'Черновик задачи',
                            style: type.labelMedium?.copyWith(
                              color: t.subdued,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      draft.title,
                      style: type.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.13,
                      ),
                    ),
                    if (draft.keeper case final fields?)
                      for (final e in fields.values.entries)
                        Text('${KeeperFields.labels[e.key]}: ${e.value}'),
                    if (draft.notes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(draft.notes, style: type.bodyMedium),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(Icons.event_outlined, size: 16, color: t.subdued),
                        Text(
                          due == null
                              ? (draft.keeper == null
                                    ? 'Без срока'
                                    : 'Точная дата и время проверяются в форме')
                              : '${l10n.formatShortDate(due)} · ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(due), alwaysUse24HourFormat: true)}',
                          style: type.bodyMedium?.copyWith(color: t.subdued),
                        ),
                      ],
                    ),
                    for (final step in draft.checklist)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Icon(
                                Icons.check_box_outline_blank_rounded,
                                size: 14,
                                color: t.subdued,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(child: Text(step, style: type.bodyMedium)),
                          ],
                        ),
                      ),
                    if (turn.saved)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'В переписке сохранён исходный черновик. Итоговые поля задачи — в плане.',
                          style: type.bodySmall?.copyWith(color: t.subdued),
                        ),
                      ),
                    if (!turn.saved &&
                        !turn.discarded &&
                        (draft.keeper == null || current)) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (onDiscard != null)
                            TextButton(
                              onPressed: onDiscard,
                              child: const Text('Отбросить'),
                            ),
                          QDoneActionKey(
                            key: latest
                                ? const ValueKey('assistant-review')
                                : null,
                            label: draft.keeper == null
                                ? 'Добавить в план'
                                : 'Проверить и сохранить',
                            icon: Icons.playlist_add_check_rounded,
                            primary: true,
                            onPressed: onReview,
                          ),
                          TextButton(
                            key: latest
                                ? const ValueKey('assistant-edit')
                                : null,
                            onPressed: onEdit,
                            child: const Text('Редактировать'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}
