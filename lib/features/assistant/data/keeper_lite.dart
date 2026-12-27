import 'package:flutter/services.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import '../domain/keeper_calendar.dart';
import '../domain/keeper_task_attributes.dart';
import '../domain/keeper_explicit_steps.dart';
import '../domain/keeper_explicit_note.dart';
import '../domain/keeper_explicit_step_edit.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

enum KeeperAvailability { unsupported, absent, ready, invalid }

class KeeperInstallation {
  const KeeperInstallation(this.availability, [this.version]);
  final KeeperAvailability availability;
  final String? version;
}

class KeeperBridge {
  const KeeperBridge();
  // Stable channel protocol name: existing installations must survive upgrades.
  static const channel = MethodChannel('qdone/keeper_lite_09');
  static final _modelVersion = RegExp(
    r'^(?:0|[1-9][0-9]{0,3})(?:\.(?:0|[1-9][0-9]{0,3})){1,2}$',
  );

  Future<KeeperInstallation> installation() async {
    try {
      final status = await channel.invokeMethod<String>('status');
      if (status == 'ready') {
        return const KeeperInstallation(KeeperAvailability.ready, '0.9');
      }
      if (status != null && status.startsWith('ready:')) {
        final version = status.substring('ready:'.length);
        if (_modelVersion.hasMatch(version)) {
          return KeeperInstallation(KeeperAvailability.ready, version);
        }
        return const KeeperInstallation(KeeperAvailability.invalid);
      }
      return const KeeperInstallation(KeeperAvailability.absent);
    } on MissingPluginException {
      return const KeeperInstallation(KeeperAvailability.unsupported);
    } on PlatformException {
      return const KeeperInstallation(KeeperAvailability.invalid);
    }
  }

  Future<KeeperAvailability> status() async =>
      (await installation()).availability;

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

/// Conservative mobile KEEPER Lite: the model identifies spans, never actions on the user's database.
/// Only the latest displayed, unsaved card in *this* conversation is eligible for a correction.
class KeeperLiteModel implements LocalConversationModel {
  const KeeperLiteModel(this.bridge, {this.version});
  final KeeperBridge bridge;
  final String? version;
  @override
  String get displayName =>
      version == null ? 'Кипер Lite' : 'Кипер Lite · $version';
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    // A stopped/failed inference produced no proposal: it must neither
    // shadow the last card nor revive an older saved/discarded task.
    ChatTurn? last;
    for (final turn in history.reversed) {
      if (turn.kind == ChatTurnKind.failed ||
          turn.kind == ChatTurnKind.stopped) {
        continue;
      }
      last = turn;
      break;
    }
    final active =
        last?.kind == ChatTurnKind.reply &&
            last?.saved == false &&
            last?.discarded == false &&
            last?.draft?.keeper != null
        ? last?.draft
        : null;
    final context = active == null
        ? ''
        : active.keeper!.needsTitle
        ? 'Черновик задачи: без названия. Требуется название.'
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
    KeeperTaskAttributes attrs;
    try {
      attrs = KeeperTaskAttributes.parse(input);
    } on FormatException catch (error) {
      return propose(
        input,
        const {},
        active,
        localNow: localNow,
        attributeError: error.message,
      );
    }
    if (attrs.found && attrs.input.isEmpty) {
      // Exactly specified UI fields on this conversation's current draft.
      // No model inference, task lookup, confirmation or database writes.
      if (active == null || active.keeper!.paused) {
        return propose(
          input,
          const {},
          active,
          localNow: localNow,
          attributeError:
              'Укажите задачу для этих параметров. Сохранённые задачи из чата не меняются.',
        );
      }
      return LocalReply(
        text: 'Параметры черновика уточнены. Проверьте карточку.',
        draft: TaskSuggestion(
          title: active.title,
          notes: active.notes,
          localDue: active.localDue,
          checklist: active.checklist,
          keeper: active.keeper!.next(
            source: input,
            // A metadata-only edit does not resolve a previous rejected
            // date/title correction. Keep its explicit save-without-edit cue.
            locked: active.keeper!.unappliedEdit,
            unappliedEdit: active.keeper!.unappliedEdit,
            energy: attrs.energy,
            values: {
              ...active.keeper!.values,
              if (attrs.priority case final p?)
                'PRIORITY': p.label.toLowerCase(),
            },
          ),
        ),
      );
    }
    Map<Object?, Object?> result;
    try {
      result = await bridge.predict(attrs.input, context);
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
    return propose(
      attrs.input,
      result,
      active,
      localNow: localNow,
      sourceInput: input,
      parsedAttributes: attrs,
    );
  }

  static LocalReply propose(
    String input,
    Map<Object?, Object?> result,
    TaskSuggestion? active, {
    DateTime? localNow,
    String? attributeError,
    String? sourceInput,
    KeeperTaskAttributes? parsedAttributes,
  }) {
    final intent = result['intent'];
    // Rejected corrections create a current revision of the *unchanged*
    // proposal, never a partial save. An explicit hold/cancel is different:
    // neither another unknown utterance nor typed «да» releases that hold.
    TaskSuggestion? revisited({bool rejected = false, bool pause = false}) {
      if (active == null) return null;
      final prior = active.keeper!;
      return TaskSuggestion(
        title: active.title,
        notes: active.notes,
        localDue: active.localDue,
        checklist: active.checklist,
        keeper: prior.next(
          locked: pause || rejected || prior.locked,
          unappliedEdit:
              !pause && !prior.paused && (rejected || prior.unappliedEdit),
        ),
      );
    }

    LocalReply lockedReply(String message) =>
        LocalReply(text: message, draft: revisited(rejected: true));
    // A native cancellation wins even if a trailing note cannot be parsed.
    if (intent == 'CANCEL' ||
        result['authorization'] == 'CANCEL' ||
        result['decision'] == 'CANCEL') {
      return LocalReply(
        text: active == null
            ? 'Нет актуального черновика для этого действия.'
            : 'Сохранение на паузе. Ничего не добавлено в план.',
        draft: revisited(pause: true),
      );
    }
    KeeperExplicitNote? note;
    try {
      note = KeeperExplicitNote.parse(input);
    } on FormatException catch (e) {
      return lockedReply(e.message);
    }
    final noteMasked = note?.mask(input) ?? input;
    if (RegExp(
      r'(?<![а-яё])(?:не сохраняй(?:те)?|не надо сохранять|не подтверждаю|не (?:трогай(?:те)?|меняй(?:те)?|изменяй(?:те)?|добавляй(?:те)?|удаляй(?:те)?|убирай(?:те)?|заменяй(?:те)?|записывай(?:те)?)|ничего не (?:делай|меняй|добавляй|удаляй|записывай)|оставь(?:те)? (?:вс[её] )?как есть|не (?:надо|нужно) (?:менять|добавлять|удалять|убирать|заменять|записывать|сохранять))(?![а-яё])',
      caseSensitive: false,
    ).hasMatch(noteMasked)) {
      return LocalReply(
        text: 'Сохранение на паузе. Ничего не добавлено в план.',
        draft: revisited(pause: true),
      );
    }
    if (attributeError != null) return lockedReply(attributeError);
    // «Пока не знаю» is uncertainty, not a cancellation or a task title.
    // If the user also gives a concrete instruction, don't apply half of it.
    if (active != null &&
        RegExp(
          r'^\s*(?:я\s+)?пока\s+не\s+(?:знаю|решил[аи]?|определил(?:ся|ась|ись)|понял[аи]?|уверен[аы]?)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(noteMasked)) {
      return lockedReply('Хорошо, оставил прежние значения.');
    }
    if (active != null &&
        active.keeper?.needsTitle == true &&
        !active.keeper!.paused &&
        !KeeperExplicitStepEdit.looksLike(input) &&
        note == null) {
      final supplied = _titleResponse(input, intent);
      if (supplied != null) {
        return LocalReply(
          text: 'Название уточнено. Проверьте карточку.',
          draft: TaskSuggestion(
            title: supplied,
            notes: active.notes,
            localDue: active.localDue,
            checklist: active.checklist,
            keeper: active.keeper!.next(
              needsTitle: false,
              energy: parsedAttributes?.energy,
              values: {
                ...active.keeper!.values,
                if (parsedAttributes?.priority case final p?)
                  'PRIORITY': p.label.toLowerCase(),
              },
            ),
          ),
        );
      }
      // Acknowledgements or help must not become a name. Let the usual
      // intent guards handle cancellation, updates and independent CREATE.
      if (intent == 'OTHER') {
        return LocalReply(
          text: 'Укажите только название, например: «Название: Утренний план».',
          draft: revisited(),
        );
      }
    }
    if (intent == 'IDENTITY' || intent == 'GREETING' || intent == 'HELP') {
      return LocalReply(
        text:
            'Я Кип, полное имя Кипер. Я работаю на телефоне: выделяю из фразы задачу, даты и подзадачи. В план задача попадёт только после того, как вы нажмёте «Сохранить».',
        draft: revisited(),
      );
    }
    if (intent == 'CONFIRM') {
      return LocalReply(
        text: active == null
            ? 'Нет актуального черновика для этого действия.'
            : 'Сообщение не меняет план. Чтобы продолжить, выберите действие на актуальной карточке.',
        draft: revisited(),
      );
    }
    if (intent != 'CREATE' && intent != 'UPDATE') {
      return lockedReply('Не разобрал сообщение. Уточните, что нужно сделать.');
    }
    if (intent == 'UPDATE' && active == null) {
      return LocalReply(
        text:
            'Какую задачу вы имеете в виду? Опишите новый черновик целиком. Уже сохранённые задачи из чата не меняются.',
      );
    }
    if (result['decision'] != (intent == 'UPDATE' ? 'CORRECT' : 'CREATE')) {
      return lockedReply('Не понял, какое изменение внести. План не изменён.');
    }
    final fields = <String, List<String>>{};
    final update = intent == 'UPDATE';
    KeeperExplicitSteps? explicit;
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
      if (key == 'PRIORITY' &&
          KeeperTaskAttributes.protectedSpan(input, a, b)) {
        continue;
      }
      (fields[key] ??= []).add(v);
    }
    // A whole, explicit checklist command may revise only the current unsaved
    // draft after the model's UPDATE/CORRECT gate and validated source spans.
    if (KeeperExplicitStepEdit.looksLike(input)) {
      if (note != null || parsedAttributes?.found == true) {
        return lockedReply(
          'Укажите одно изменение подзадачи отдельно от остальных полей.',
        );
      }
      if (!update ||
          active?.keeper == null ||
          active!.keeper!.paused ||
          (result['authorization'] != null &&
              result['authorization'] != 'NONE')) {
        return lockedReply('Уточните действие с текущим черновиком.');
      }
      try {
        final edit = KeeperExplicitStepEdit.parse(input)!;
        if (edit.kind == KeeperStepEditKind.add &&
            fields.containsKey('REMOVE_SUBTASK')) {
          return lockedReply(
            'Не удалось однозначно определить изменение списка.',
          );
        }
        // Extra model fields may be part of the literal operand, but not a
        // competing title/time/category/etc. outside of it.
        for (final item in spans) {
          if (item['label'] == 'SUBTASK' || item['label'] == 'REMOVE_SUBTASK') {
            continue;
          }
          final a = item['start'] as int, b = item['end'] as int;
          if (!edit.ranges.any((r) => a >= r.start && b <= r.end)) {
            return lockedReply('Уточните одно изменение списка подзадач.');
          }
        }
        final checklist = edit.apply(active.checklist);
        return LocalReply(
          text:
              'Список подзадач уточнён. Проверьте новую карточку перед сохранением.',
          draft: TaskSuggestion(
            title: active.title,
            notes: active.notes,
            localDue: active.localDue,
            checklist: checklist,
            keeper: active.keeper!.next(source: input),
          ),
        );
      } on FormatException catch (e) {
        return lockedReply(e.message);
      }
    }
    final effectiveSpans = <Map>[];
    if (note != null) {
      if (update &&
          (result['authorization'] != null &&
              result['authorization'] != 'NONE')) {
        return lockedReply('Уточните описание текущего черновика.');
      }
      if (!update && active != null && noteMasked.trim().isEmpty) {
        return lockedReply('Уточните, описание какой задачи нужно изменить.');
      }
      fields.clear();
    }
    for (final item in spans) {
      final a = item['start'] as int, b = item['end'] as int;
      if (item['label'] == 'PRIORITY' &&
          KeeperTaskAttributes.protectedSpan(input, a, b)) {
        continue;
      }
      if (note?.includes(a, b) == true) continue;
      if (note?.overlaps(a, b) == true) {
        // An explicitly labeled parent title in the remaining source is
        // authoritative; otherwise a cross-boundary span is ambiguous.
        if (!update &&
            item['label'] == 'TITLE' &&
            _explicitParentTitle(noteMasked) != null) {
          continue;
        }
        return lockedReply(
          'Уточните границу названия, описания и других полей.',
        );
      }
      effectiveSpans.add(item as Map);
      if (note != null) {
        (fields[item['label'] as String] ??= []).add(item['text'] as String);
      }
    }
    // Never use a grammar to bypass a negative/destructive intent or the
    // model's authorization gate. Every native UTF-16 span was validated above.
    if (!update && !fields.containsKey('REMOVE_SUBTASK')) {
      try {
        explicit = KeeperExplicitSteps.parse(noteMasked);
      } on FormatException catch (e) {
        return lockedReply(e.message);
      }
      if (explicit != null) {
        fields.clear();
        for (final item in effectiveSpans) {
          final a = item['start'] as int, b = item['end'] as int;
          if (a >= explicit.start && b <= explicit.end) continue;
          if (a < explicit.end && b > explicit.start) {
            return lockedReply('Уточните границу списка и полей задачи.');
          }
          (fields[item['label'] as String] ??= []).add(item['text'] as String);
        }
        (fields['SUBTASK'] ??= []).addAll(explicit.items);
      }
    }
    final parentInput = explicit?.parentText(noteMasked) ?? noteMasked;
    // Two fragments of a single source-proven week+weekday may be repaired;
    // all other multiple DATE fields still hit the ambiguity gate below.
    final now = localNow ?? DateTime.now();
    if (fields['DATE']?.length == 2 && !fields.containsKey('OLD_DATE')) {
      final dateFragments = <({int start, int end})>[
        for (final item in effectiveSpans)
          if (item['label'] == 'DATE' &&
              (explicit == null ||
                  (item['end'] as int) <= explicit.start ||
                  (item['start'] as int) >= explicit.end))
            (start: item['start'] as int, end: item['end'] as int),
      ];
      final titleRanges = <({int start, int end})>[
        for (final item in effectiveSpans)
          if (item['label'] == 'TITLE')
            (start: item['start'] as int, end: item['end'] as int),
      ];
      final recovered = KeeperCalendar.coalesceWeekDate(
        noteMasked,
        dateFragments,
        anchor: now,
        titleRange: titleRanges.length == 1 ? titleRanges.single : null,
        titleSpan: fields['TITLE']?.length == 1
            ? fields['TITLE']!.single
            : null,
        update: update,
      );
      if (recovered != null) fields['DATE'] = [recovered];
    }
    final relativeEdit =
        update &&
        RegExp(
          r'^(?:перенеси\s+)?на (?:один )?день (?:позже|раньше)[.!]?$',
          caseSensitive: false,
        ).hasMatch(input.trim());
    // Multiple alternatives and destructive subtask edits must not be silently applied.
    // More than one title/time/date etc. likewise needs clarification. An unresolved
    // change intentionally disables older snapshots until a new explicit draft.
    if (RegExp(
          r'(?:^|\s)(или|либо)(?:\s|$)',
          caseSensitive: false,
        ).hasMatch(noteMasked) ||
        fields.containsKey('REMOVE_SUBTASK') ||
        fields.entries.any((e) => e.key != 'SUBTASK' && e.value.length != 1) ||
        (update &&
            !relativeEdit &&
            note == null &&
            fields.keys.every((k) => k.startsWith('OLD_')))) {
      return lockedReply(
        'Поправка неоднозначна. Укажите одно итоговое значение.',
      );
    }
    if (update && active!.keeper!.paused) {
      return lockedReply(
        'Карточка на паузе. Сформулируйте новую задачу целиком.',
      );
    }
    // A user-labeled compact form is unambiguous when the graph omits TITLE.
    // Never use a whole unsplit utterance as an invented task name.
    final labeledTitle = !update
        ? RegExp(
            r'^\s*(?:поставь|создай|добавь)\s+задачу\s+([^,;:]{1,100}?)\s*[,;]?\s+(?=(?:дата|время)\s*:?\s*\d)',
            caseSensitive: false,
          ).firstMatch(parentInput)?.group(1)?.trim()
        : null;
    final explicitTitle = !update ? _explicitParentTitle(parentInput) : null;
    var title =
        explicitTitle ??
        fields['TITLE']?.single ??
        (update ? active!.title : labeledTitle) ??
        '';
    final needsTitle = title.trim().isEmpty;
    final schedule = KeeperCalendar.phrases(
      parentInput,
      dateSpan: fields['DATE']?.single,
      timeSpan: fields['TIME']?.single,
      titleSpan: fields['TITLE']?.single,
      anchor: now,
      update: update,
    );
    final old = update ? active!.keeper : null;
    final dateEdit = update
        ? KeeperCalendar.dateCorrection(parentInput, now)
        : null;
    if (dateEdit != null && dateEdit.oldDate != old?.dateKey) {
      return lockedReply(
        'Указанная прежняя дата отличается от даты черновика. Уточните дату.',
      );
    }
    final clockEdit = update
        ? KeeperCalendar.clockCorrection(parentInput)
        : null;
    // A previously absent clock can be supplied by an exact old/new phrase:
    // there is no known field to contradict. An unresolved stored clock is not
    // absent, and a known conflicting clock still locks the stale draft.
    final previousClockPresent =
        old?.timeKey != null || old?.values.containsKey('TIME') == true;
    if (clockEdit != null &&
        previousClockPresent &&
        clockEdit.oldTime != old?.timeKey) {
      return lockedReply(
        'Указанное прежнее время отличается от времени черновика. Какое время оставить?',
      );
    }
    if (update &&
        old?.dateKey != null &&
        fields['OLD_DATE'] != null &&
        KeeperCalendar.dateKey(
              fields['OLD_DATE']!.single,
              now,
              previous: old?.resolvedDate,
            ) !=
            old!.dateKey) {
      return lockedReply(
        'Указанная прежняя дата отличается от даты черновика. Уточните дату.',
      );
    }

    if (update &&
        old?.timeKey != null &&
        fields['OLD_TIME'] != null &&
        KeeperCalendar.timeKey(fields['OLD_TIME']!.single) != old?.timeKey) {
      return lockedReply(
        'Указанное прежнее время отличается от времени черновика. Какое время оставить?',
      );
    }
    final dk = schedule.attemptedDate
        ? KeeperCalendar.dateKey(
            schedule.date,
            now,
            previous: old?.resolvedDate,
          )
        : old?.dateKey;
    final tk = schedule.attemptedTime
        ? KeeperCalendar.timeKey(schedule.time)
        : old?.timeKey;
    // A proposed schedule edit is atomic at draft level. If any attempted
    // temporal value is unresolved, do not clear a prior absolute key, replace
    // its source fields, or partially apply another proposed change.
    if (update &&
        ((schedule.attemptedDate && dk == null) ||
            (schedule.attemptedTime && tk == null))) {
      return lockedReply('Не удалось однозначно определить дату или время.');
    }
    if (!update &&
        schedule.date != null &&
        dk != null &&
        title.toLowerCase().endsWith(' ${schedule.date}')) {
      final shorter = title
          .substring(0, title.length - schedule.date!.length)
          .trimRight();
      if (shorter.isNotEmpty) title = shorter;
    }
    final location = RegExp(
      r'(?:^|[,;]\s*)место\s*[:\-]?\s+([^,;]+?)(?=\s+(?:(?:вторая|первая)\s+)?подзадача|[,;]|$)',
      caseSensitive: false,
    ).firstMatch(parentInput)?.group(1)?.trim();
    final priorNotes = update ? active!.notes : '';
    final legacyLocation =
        old?.descriptionText == null && old?.locationText == null
        ? RegExp(r'^Место: ([^\r\n]+)$').firstMatch(priorNotes)?.group(1)
        : null;
    final previousLocation = old?.locationText ?? legacyLocation;
    final previousDescription =
        old?.descriptionText ??
        (previousLocation != null && priorNotes == 'Место: $previousLocation'
            ? ''
            : priorNotes);
    final locationChanged = location != null && location.isNotEmpty;
    // A manually edited flat description may no longer correspond to its
    // old provenance. Never restore stale metadata over that user text.
    if ((note != null || locationChanged) &&
        !(note != null && locationChanged) &&
        (old?.descriptionText != null || old?.locationText != null)) {
      final recordedNotes = [
        if (old?.descriptionText?.isNotEmpty == true) old!.descriptionText!,
        if (old?.locationText?.isNotEmpty == true)
          'Место: ${old!.locationText!}',
      ].join('\n');
      if (recordedNotes != priorNotes) {
        return lockedReply('Уточните описание и место одной новой записью.');
      }
    }
    // A legacy mixed note containing a field-like location line has no known
    // provenance. Do not silently drop it on a replacement request.
    if ((note != null || locationChanged) &&
        !(note != null && locationChanged) &&
        old?.descriptionText == null &&
        old?.locationText == null &&
        legacyLocation == null &&
        RegExp(r'(?:^|\n)Место: ').hasMatch(priorNotes)) {
      return lockedReply('Уточните описание и место одной новой записью.');
    }
    final newDescription = note?.text ?? previousDescription;
    final newLocation = locationChanged ? location : previousLocation;
    final notes = note == null && !locationChanged
        ? priorNotes
        : [
            if (newDescription.isNotEmpty) newDescription,
            if (newLocation != null && newLocation.isNotEmpty)
              'Место: $newLocation',
          ].join('\n');
    if (notes.length > TaskSuggestion.maxInputLength) {
      return lockedReply(
        'Описание слишком длинное. Уточните его в новой записи.',
      );
    }
    final values = <String, String>{
      if (update) ...active!.keeper!.values,
      for (final k in KeeperFields.labels.keys)
        if (fields[k] != null) k: fields[k]!.single,
      if (parsedAttributes?.priority case final p?)
        'PRIORITY': p.label.toLowerCase(),
      if (schedule.date != null) 'DATE': schedule.date!,
      if (schedule.time != null) 'TIME': schedule.time!,
    };
    if (location != null &&
        values['CATEGORY']?.toLowerCase() == location.toLowerCase() &&
        !RegExp(
          r'(?:^|[,;]\s*)категория(?:\s|:)',
          caseSensitive: false,
        ).hasMatch(noteMasked)) {
      if (update && old?.values['CATEGORY'] != null) {
        values['CATEGORY'] = old!.values['CATEGORY']!;
      } else {
        values.remove('CATEGORY');
      }
    }
    if (explicitTitle != null &&
        values['CATEGORY']?.toLowerCase() == explicitTitle.toLowerCase() &&
        !RegExp(
          r'(?:^|[;,\s])категория\s*:',
          caseSensitive: false,
        ).hasMatch(parentInput)) {
      values.remove('CATEGORY');
    }
    final checklist = <String>[
      if (update) ...active!.checklist,
      for (final step in fields['SUBTASK'] ?? const <String>[])
        if (location == null ||
            step.trim().toLowerCase() != 'место ${location.toLowerCase()}')
          step,
    ];
    String noteKey(String s) => s
        .trim()
        .toLowerCase()
        .replaceAll('ё', 'е')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (note != null &&
        (noteKey(note.text) == noteKey(title) ||
            checklist.any((step) => noteKey(step) == noteKey(note!.text)) ||
            values.values.any(
              (value) => noteKey(value) == noteKey(note!.text),
            ) ||
            (newLocation != null &&
                (noteKey(note.text) == noteKey(newLocation) ||
                    noteKey(note.text) == noteKey('Место: $newLocation'))))) {
      return lockedReply(
        'Описание повторяет другое поле. Уточните отдельное описание.',
      );
    }
    final d = TaskSuggestion(
      title: title,
      notes: notes,
      checklist: explicit == null ? checklist.toSet() : checklist,
      keeper: update
          ? active!.keeper!.next(
              source: sourceInput ?? input,
              energy: parsedAttributes?.energy,
              values: values,
              replaceSchedule: true,
              needsTitle: needsTitle,
              descriptionText: note != null || locationChanged
                  ? newDescription
                  : null,
              locationText: note != null || locationChanged
                  ? newLocation
                  : null,
              dateKey: dk,
              timeKey: tk,
            )
          : KeeperFields(
              source: sourceInput ?? input,
              energy: parsedAttributes?.energy,
              values: values,
              needsTitle: needsTitle,
              descriptionText: note != null || locationChanged
                  ? newDescription
                  : null,
              locationText: note != null || locationChanged
                  ? newLocation
                  : null,
              dateKey: dk,
              timeKey: tk,
            ),
    );
    return LocalReply(
      text: needsTitle
          ? 'Как назвать задачу? Остальные распознанные поля сохранены в черновике.'
          : update
          ? 'Предлагаю новую редакцию черновика. Проверьте изменения.'
          : 'Проверьте, правильно ли я разобрал вашу запись.',
      draft: d,
    );
  }

  static String? _explicitParentTitle(String input) {
    final matches = RegExp(
      r'(?:^|[;,\s])(?:название|заголовок)\s*:\s*[«"]?([^;,\n«»"]{1,200})[»"]?',
      caseSensitive: false,
    ).allMatches(input).toList();
    if (matches.length != 1) return null;
    final value = matches.single[1]!.trim();
    // An unquoted title with a trailing field marker is not a clean title.
    if (RegExp(
          r'(?:^|\s)(?:дата|время|категория|подзадач[аи]|приоритет)\s*:',
          caseSensitive: false,
        ).hasMatch(value) ||
        RegExp(r'\d{1,2}(?::|\.)\d{2}').hasMatch(value)) {
      return null;
    }
    return value.isEmpty ? null : value;
  }

  static String? _titleResponse(String input, Object? intent) {
    final s = input.trim();
    if (s.isEmpty ||
        s.length > 200 ||
        s.contains('\n') ||
        s.contains('?') ||
        {
          'CONFIRM',
          'CANCEL',
          'HELP',
          'GREETING',
          'IDENTITY',
        }.contains(intent)) {
      return null;
    }
    final m = RegExp(
      r'^(?:название|заголовок|назови)\s*:?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(s);
    final title = (m?[1] ?? s)
        .trim()
        .replaceFirst(RegExp(r'^[«"]'), '')
        .replaceFirst(RegExp(r'[»"]$'), '')
        .trim();
    if (title.isEmpty ||
        RegExp(
          r'(?:^|\s)(?:да|нет|подтверждаю|согласен|отмена|отмени(?:ть)?|отбрось|сохрани(?:ть)?|не|или|либо|перенеси(?:те)?|исправь(?:те)?|добавь(?:те)?|создай(?:те)?|поставь(?:те)?|спасибо|хорошо|верно|ок|супер|подзадач[аиу]|дата|время|приоритет|категория|напомни|повтор|сегодня|завтра|послезавтра)(?:[\s,.:!?]|$)',
          caseSensitive: false,
        ).hasMatch(title) ||
        RegExp(r'\d{1,2}(?::|\.)\d{2}').hasMatch(title)) {
      return null;
    }
    if (intent == 'UPDATE' && m == null) return null;
    return title;
  }
}
