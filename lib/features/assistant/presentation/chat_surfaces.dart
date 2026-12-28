import 'package:qdone/features/assistant/presentation/chat_copy_action.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/assistant/presentation/keeper_thinking.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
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
        for (final (icon, label, note) in [
          ...assistantSamples,
          if (hasModel)
            (
              Icons.playlist_add_rounded,
              'Несколько задач',
              'Создай задачи:\n1. Завтра в 10:00 купить продукты\n2. Завтра в 18:00 позвонить коллеге',
            ),
        ])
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
    this.onResume,
    required this.latest,
    this.current = true,
    this.motionStyle = KeeperMotionStyle.qbix,
    this.defaultReminderMinutes = 15,
    this.now,
    this.batchCoincidences = 0,
    this.savedActionCard,
  });
  final ChatTurn turn;
  final VoidCallback? onEdit, onReview, onRestore, onDiscard, onResume;
  final bool latest, current;
  final KeeperMotionStyle motionStyle;
  final int defaultReminderMinutes;
  final DateTime? now;
  final int batchCoincidences;
  final Widget? savedActionCard;
  static String _offsetLabel(List<int> offsets) => offsets.isEmpty
      ? 'Без напоминания'
      : offsets.map(TaskFormOffset.label).join(' и ');

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final draft = turn.draft;
    final due = draft?.localDue;
    final l10n = MaterialLocalizations.of(context);
    final keeper = draft?.keeper;
    final historical = turn.saved || turn.discarded || !current;
    final proposal = keeper == null
        ? null
        : KeeperReview.forSuggestion(draft!, historical: historical);
    final warnings = <String>[
      if (!historical && proposal != null) ...[
        if (proposal.needsTitle) 'название',
        for (final entry in proposal.remaining.entries)
          entry.value.isEmpty
              ? entry.key.label
              : '${entry.key.label} («${entry.value}»)',
      ],
    ];
    final snapshotSchedule = <String>[
      if (proposal?.date != null) l10n.formatShortDate(proposal!.date!),
      if (proposal?.time != null)
        l10n.formatTimeOfDay(proposal!.time!, alwaysUse24HourFormat: true),
    ];
    final minutes =
        proposal?.displayedReminder(
          defaultReminderMinutes,
          now ?? DateTime.now(),
        ) ??
        defaultReminderMinutes;
    final priorityText =
        proposal?.remaining.containsKey(TaskFormField.priority) == true
        ? 'Приоритет не определён'
        : '${(proposal?.priority ?? TaskPriority.medium).label} приоритет';
    final repeatText =
        proposal?.remaining.containsKey(TaskFormField.repeat) == true
        ? 'Повтор не определён'
        : proposal?.repeatText ?? RecurrenceType.none.label;
    final reminderText =
        historical && proposal != null && proposal.minutes == null
        ? 'Напоминание не указано в записи'
        : proposal?.remaining.containsKey(TaskFormField.reminder) == true
        ? 'Напоминание не определено'
        : proposal?.reminderSpec != null
        ? _offsetLabel(
            proposal!.displayedOffsets(
              defaultReminderMinutes,
              now ?? DateTime.now(),
            ),
          )
        : minutes < 0
        ? 'Без напоминания'
        : TaskFormOffset.label(minutes);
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            15,
                            12,
                            0,
                            12,
                          ),
                          child: Text(
                            turn.batchIndex == null
                                ? turn.input
                                : 'Задача №${turn.batchIndex} из ${turn.batchCount}:\n${turn.input}',
                            style: type.bodyMedium?.copyWith(height: 1.4),
                          ),
                        ),
                      ),
                      ChatCopyAction(
                        key: ValueKey('assistant-copy-${turn.id}'),
                        text: turn.input,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 13),
        if (turn.kind == ChatTurnKind.pending)
          _ReplyBubble(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: KeeperThinkingIndicator(style: motionStyle),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Готовлю ответ…',
                    style: type.bodyMedium?.copyWith(color: t.foreground),
                  ),
                ),
              ],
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
              child: _ReplyBubble(
                child: Text(
                  turn.answer,
                  style: type.bodyMedium?.copyWith(
                    height: 1.45,
                    color: t.foreground,
                  ),
                ),
              ),
            ),
          if (savedActionCard != null) savedActionCard!,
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
                    if (batchCoincidences > 0)
                      Text(
                        'Ещё карточек этой группы на ту же дату и минуту: $batchCoincidences. Длительность задач не учитывается.',
                        style: type.bodySmall?.copyWith(color: t.warning),
                      ),
                    const SizedBox(height: 7),
                    Text(
                      draft.title.isEmpty ? 'Название не указано' : draft.title,
                      style: type.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.13,
                      ),
                    ),
                    if (proposal != null) ...[
                      Text(
                        '${proposal.category?.name ?? TaskFormCategories.personal.name} · $priorityText',
                      ),
                      if (proposal.energy != null) Text(proposal.energy!.label),
                      Text('$repeatText · $reminderText'),
                      if (warnings.isNotEmpty)
                        Text(
                          'Нужно уточнить: ${warnings.join(", ")}.',
                          style: type.bodySmall?.copyWith(color: t.warning),
                        ),
                    ],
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
                          historical && proposal != null
                              ? (snapshotSchedule.isEmpty
                                    ? 'Срок не сохранился в истории'
                                    : snapshotSchedule.join(' · '))
                              : proposal != null
                              ? [
                                  proposal.date == null
                                      ? 'Дата не определена'
                                      : l10n.formatShortDate(proposal.date!),
                                  proposal.time == null
                                      ? 'Время не определено'
                                      : l10n.formatTimeOfDay(
                                          proposal.time!,
                                          alwaysUse24HourFormat: true,
                                        ),
                                ].join(' · ')
                              : due == null
                              ? 'Без срока'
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
                    if (!historical && keeper?.unappliedEdit == true)
                      const Text(
                        'Поправка не применена. Ниже можно сохранить прежние значения или отредактировать их.',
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
                          if (onResume != null)
                            TextButton(
                              onPressed: onResume,
                              child: const Text('Вернуть к редактированию'),
                            ),
                          QDoneActionKey(
                            key: latest
                                ? const ValueKey('assistant-review')
                                : null,
                            label: draft.keeper == null
                                ? 'Добавить в план'
                                : (proposal!.canQuickSave(now ?? DateTime.now())
                                      ? (keeper!.unappliedEdit
                                            ? 'Сохранить без поправки'
                                            : 'Сохранить')
                                      : 'Уточнить в форме'),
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

class _ReplyBubble extends StatelessWidget {
  const _ReplyBubble({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: .88,
        alignment: AlignmentDirectional.centerStart,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            label: 'Кипер',
            liveRegion: true,
            child: Material(
              color: t.elevatedSurface,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(5),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(18),
                  bottomEnd: Radius.circular(18),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
