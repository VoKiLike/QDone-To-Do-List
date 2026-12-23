import 'package:flutter/services.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

enum KeeperAvailability { unsupported, absent, ready, invalid }

class KeeperBridge {
  const KeeperBridge();
  static const channel = MethodChannel('qdone/keeper_lite_09');
  Future<KeeperAvailability> status() async {
    try {
      final status = await channel.invokeMethod<String>('status');
      return status == 'ready'
          ? KeeperAvailability.ready
          : KeeperAvailability.absent;
    } on MissingPluginException {
      return KeeperAvailability.unsupported;
    } on PlatformException {
      return KeeperAvailability.invalid;
    }
  }

  Future<bool> install() async =>
      await channel.invokeMethod<bool>('import') ?? false;
  Future<bool> remove() async =>
      await channel.invokeMethod<bool>('remove') ?? false;
  Future<void> release() async {
    try {
      await channel.invokeMethod<void>('release');
    } on MissingPluginException {
      // Ordinary QDone has no native inference plugin.
    } on PlatformException {
      /* A stopped engine already released its session. */
    }
  }

  Future<Map<Object?, Object?>> predict(String text, String context) async =>
      await channel.invokeMapMethod<Object?, Object?>('predict', {
        'text': text,
        'context': context,
      }) ??
      (throw const FormatException('Кипер не вернул ответ.'));
}

/// Conservative mobile Preview: the model identifies spans, never actions on the user's database.
/// Only the latest displayed, unsaved card in *this* conversation is eligible for a correction.
class KeeperLiteModel implements LocalConversationModel {
  const KeeperLiteModel(this.bridge);
  final KeeperBridge bridge;
  @override
  String get displayName => 'Кипер Lite · 0.9 Preview';
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    final last = history.isEmpty ? null : history.last;
    final active =
        last?.saved == false &&
            last?.discarded == false &&
            last?.draft?.keeper != null
        ? last?.draft
        : null;
    final context = active == null
        ? ''
        : [
            'Черновик задачи: ${active.title}',
            for (final k in const [
              'DATE',
              'TIME',
              'SUBTASK',
              'CATEGORY',
              'PRIORITY',
              'REPEAT',
              'REMINDER',
            ])
              if (k == 'SUBTASK' && active.checklist.isNotEmpty)
                'Подзадачи: ${active.checklist.join(', ')}'
              else if (active.keeper!.values[k] != null)
                '${KeeperFields.labels[k]}: ${active.keeper!.values[k]}',
            'Требуется просмотр карточки.',
          ].join('. ');
    if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
    Map<Object?, Object?> result;
    try {
      result = await bridge.predict(input, context);
    } on PlatformException catch (e) {
      if (e.code == 'input') {
        throw const FormatException(
          'Разбейте длинную запись на части или упростите текст.',
        );
      }
      throw const FormatException(
        'Модель недоступна. Проверьте её в настройках помощника.',
      );
    }
    if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
    return propose(input, result, active);
  }

  static LocalReply propose(
    String input,
    Map<Object?, Object?> result,
    TaskSuggestion? active,
  ) {
    final intent = result['intent'];
    TaskSuggestion? revisited({required bool locked}) => active == null
        ? null
        : TaskSuggestion(
            title: active.title,
            notes: active.notes,
            localDue: active.localDue,
            checklist: active.checklist,
            keeper: active.keeper!.next(
              source: locked ? input : null,
              locked: locked || active.keeper!.locked,
            ),
          );
    LocalReply lockedReply(String message) =>
        LocalReply(text: message, draft: revisited(locked: true));
    if (RegExp(
      r'(?:^|\s)(?:не сохраняй|не надо сохранять|пока не|не подтверждаю)(?:[.!?,\s]|$)',
      caseSensitive: false,
    ).hasMatch(input)) {
      return lockedReply(
        'Сохранение на паузе. Прежняя версия больше не подтверждается. Для продолжения сформулируйте задачу заново или отбросьте эту карточку.',
      );
    }
    if (intent == 'IDENTITY' || intent == 'GREETING' || intent == 'HELP') {
      return LocalReply(
        text:
            'Я Кип, полное имя Кипер. Я работаю на телефоне: выделяю из фразы задачу, даты и подзадачи. Запись появляется в плане только после проверки в форме.',
        draft: revisited(locked: intent == 'CANCEL'),
      );
    }
    if (intent == 'CONFIRM' || intent == 'CANCEL') {
      return LocalReply(
        text: active == null
            ? 'Нет актуального черновика для этого действия.'
            : 'Сообщение не меняет план. Чтобы продолжить, выберите действие на актуальной карточке.',
        draft: revisited(locked: intent == 'CANCEL'),
      );
    }
    if (intent != 'CREATE' && intent != 'UPDATE') {
      return lockedReply(
        'Не удалось однозначно определить действие. Опишите итоговую задачу целиком.',
      );
    }
    if (intent == 'UPDATE' && active == null) {
      return LocalReply(
        text:
            'Какую задачу вы имеете в виду? Опишите новый черновик целиком. Уже сохранённые задачи из чата не меняются.',
      );
    }
    if (result['decision'] != (intent == 'UPDATE' ? 'CORRECT' : 'CREATE')) {
      return lockedReply(
        'Намерение не вполне ясно. Напишите итоговую задачу целиком: я не изменил план.',
      );
    }
    final fields = <String, List<String>>{};
    final spans = result['spans'];
    if (spans is! List) {
      throw const FormatException('Не удалось прочитать поля модели.');
    }
    for (final item in spans) {
      if (item is! Map) {
        throw const FormatException('Некорректное поле модели.');
      }
      final key = item['label'],
          a = item['start'],
          b = item['end'],
          v = item['text'];
      if (key is! String ||
          a is! int ||
          b is! int ||
          a < 0 ||
          b <= a ||
          b > input.length ||
          v is! String ||
          input.substring(a, b) != v) {
        throw const FormatException('Границы распознанного текста не совпали.');
      }
      (fields[key] ??= []).add(v);
    }
    final update = intent == 'UPDATE';
    // Multiple alternatives and destructive subtask edits must not be silently applied.
    // More than one title/time/date etc. likewise needs clarification. An unresolved
    // change intentionally disables older snapshots until a new explicit draft.
    if (RegExp(
          r'(?:^|\s)(или|либо)(?:\s|$)',
          caseSensitive: false,
        ).hasMatch(input) ||
        fields.containsKey('REMOVE_SUBTASK') ||
        fields.entries.any((e) => e.key != 'SUBTASK' && e.value.length != 1) ||
        (update && fields.keys.every((k) => k.startsWith('OLD_')))) {
      return lockedReply(
        'Вижу неоднозначную поправку. Уточните итоговые значения в одной новой записи; прежняя карточка больше не активна.',
      );
    }
    if (update && active!.keeper!.locked) {
      return lockedReply(
        'Карточка на паузе. Сформулируйте новую задачу целиком.',
      );
    }
    final title = fields['TITLE']?.single ?? (update ? active!.title : null);
    if (title == null || title.trim().isEmpty) {
      return LocalReply(
        text:
            'Как назвать задачу? Отправьте ещё раз, например: «Завтра в 10:00 купить хлеб».',
      );
    }
    final values = <String, String>{
      if (update) ...active!.keeper!.values,
      for (final k in KeeperFields.labels.keys)
        if (fields[k] != null) k: fields[k]!.single,
    };
    final checklist = <String>{
      if (update) ...active!.checklist,
      ...?fields['SUBTASK'],
    };
    final d = TaskSuggestion(
      title: title,
      notes: update ? active!.notes : '',
      checklist: checklist,
      keeper: update
          ? active!.keeper!.next(source: input, values: values)
          : KeeperFields(source: input, values: values),
    );
    return LocalReply(
      text: update
          ? 'Предлагаю новую редакцию черновика. Проверьте изменения.'
          : 'Проверьте, правильно ли я разобрал вашу запись.',
      draft: d,
    );
  }
}
