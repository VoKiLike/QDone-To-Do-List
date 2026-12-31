import 'package:flutter/services.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import '../domain/keeper_reminder_spec.dart';
import '../domain/keeper_timed_action.dart';
import '../domain/keeper_pending_clause.dart';
import '../domain/keeper_repeat_spec.dart';
import '../domain/keeper_repeat_anchor.dart';
import '../domain/keeper_source_title.dart';
import '../domain/keeper_create_retry.dart';
import '../domain/keeper_colloquial_cue.dart';
import 'keeper_ru_imperatives.dart';
import '../domain/keeper_draft_route.dart';
import '../domain/keeper_source_category.dart';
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

/// Optional host-QA instrumentation. No sink is installed in production;
/// events are synchronous, in-memory only, never persisted or uploaded.
/// The native stage records exactly what was sent to inference, including
/// the post-parser input and actual context (which may differ from raw text).
sealed class KeeperTraceEvent {
  const KeeperTraceEvent();
}

final class KeeperNativeTrace extends KeeperTraceEvent {
  KeeperNativeTrace(this.text, this.context, Map<Object?, Object?> result)
    : result = Map.unmodifiable({
        ...result,
        if (result['spans'] case List spans)
          'spans': List.unmodifiable([
            for (final span in spans)
              span is Map ? Map.unmodifiable(span) : span,
          ]),
      });
  final String text, context;
  final Map<Object?, Object?> result;
}

final class KeeperDraftTrace extends KeeperTraceEvent {
  const KeeperDraftTrace(this.source, this.proposal);
  final String source;
  final LocalReply proposal;
}

/// Conservative mobile KEEPER Lite: the model identifies spans, never actions on the user's database.
/// Only the latest displayed, unsaved card in *this* conversation is eligible for a correction.
class KeeperLiteModel implements LocalConversationModel {
  const KeeperLiteModel(this.bridge, {this.version, this.trace});
  final void Function(KeeperTraceEvent)? trace;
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
    final proposal = await _reply(
      history: history,
      input: input,
      localNow: localNow,
      stop: stop,
      depth: 0,
    );
    trace?.call(KeeperDraftTrace(input, proposal));
    return proposal;
  }

  Future<Map<Object?, Object?>> _predict(String text, String context) async {
    final result = await bridge.predict(text, context);
    if (trace != null) trace!(KeeperNativeTrace(text, context, result));
    return result;
  }

  Future<LocalReply> _reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
    required int depth,
    bool requireGroundedCreate = false,
  }) async {
    // A stopped/failed inference or app-owned read query produced no proposal:
    // it must neither shadow the last card nor revive an older saved/discarded
    // task. Read-only chat answers are not native task creation context.
    ChatTurn? last;
    for (final turn in history.reversed) {
      if (turn.readOnlyQuery ||
          turn.kind == ChatTurnKind.failed ||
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
    if (KeeperDraftRoute.explicitExample(input)) {
      return _exampleReply(active);
    }
    // A standalone expression of confusion is neither an instruction to save
    // nor a refusal. A weak native CANCEL prediction may not freeze the old
    // editable proposal in this one finite, whole-utterance case.
    if (active != null && _confusion.hasMatch(input.trim())) {
      final old = active.keeper!;
      return LocalReply(
        text: old.paused
            ? 'Карточка остаётся на паузе.'
            : 'Ничего не изменил. Можно уточнить или открыть прежнюю карточку.',
        draft: _snapshot(
          active,
          old.next(locked: true, unappliedEdit: !old.paused),
        ),
      );
    }
    if (active != null &&
        !active.keeper!.paused &&
        active.keeper!.pending.isNotEmpty) {
      final answered = _answerPending(active, input, localNow);
      if (answered != null) return answered;
    }
    if (active != null &&
        !active.keeper!.paused &&
        _disableSignalsKeepTask.hasMatch(input.trim())) {
      final k = active.keeper!;
      // Explicitly remove only the signals, preserving even an unrelated
      // earlier rejection/unknown. This is a draft edit, never a database write.
      return LocalReply(
        text: 'Напоминания выключены в черновике. Остальное не изменилось.',
        draft: _snapshot(
          active,
          k.next(
            source: input,
            reminderSpec: KeeperReminderSpec(const []),
            pending: Map.of(k.pending)..remove('REMINDER'),
            locked: k.unappliedEdit && k.clarifyField != 'REMINDER',
            unappliedEdit: k.unappliedEdit && k.clarifyField != 'REMINDER',
          ),
        ),
      );
    }
    if (depth == 0 && active?.keeper != null && !active!.keeper!.paused) {
      final guard = _keepScheduleField(input);
      if (guard != null) {
        final response = await _reply(
          history: history,
          input: guard.action,
          localNow: localNow,
          stop: stop,
          depth: 1,
        );
        final current = response.draft?.keeper, old = active.keeper!;
        if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
        if (current != null &&
            current.id == old.id &&
            !current.locked &&
            (guard.field == 'TIME'
                ? current.timeKey == old.timeKey
                : current.dateKey == old.dateKey)) {
          return LocalReply(
            text: response.text,
            draft: _snapshot(response.draft!, current.next(source: input)),
          );
        }
        // Never apply half of an uncertain positive edit or a hidden change
        // to the field the user explicitly asked us not to touch.
        return LocalReply(
          text: 'Поправка не применена; прежние дата и время сохранены.',
          draft: _snapshot(active, old.next(locked: true, unappliedEdit: true)),
        );
      }
    }
    final clarification = _fillMissing(active, input, localNow);
    if (clarification != null) return clarification;
    KeeperTaskAttributes attrs;
    KeeperReminderEdit? reminders;
    KeeperTimedAction? absoluteAlarm;
    RecurrenceRule? repeat;
    String? parsingField;
    try {
      // Parse explicit clauses before the native model; UTF-16 spans below
      // must always be against the exact string passed to predict().
      parsingField = 'REMINDER';
      final maskedHead = active == null && depth == 0
          ? KeeperTimedAction.maskNominalHead(input)
          : null;
      if (maskedHead != null) {
        final tail = KeeperReminderEdit.parse(maskedHead);
        final parent = tail == null ? input : _removeReminder(input, tail);
        absoluteAlarm = KeeperTimedAction.parse(parent, localNow);
        if (absoluteAlarm != null) reminders = tail;
      }
      if (absoluteAlarm == null) reminders = KeeperReminderEdit.parse(input);
      final parent = reminders == null
          ? input
          : _removeReminder(input, reminders);
      parsingField = 'REPEAT';
      final parsed = KeeperRepeatSpec.parse(parent, localNow: localNow);
      if (parsed.error != null) throw FormatException(parsed.error!);
      repeat = parsed.rule;
      parsingField = null;
      attrs = KeeperTaskAttributes.parse(parsed.input);
    } on FormatException catch (error) {
      // Preserve source-proven fields on an explicit CREATE only. An error
      // in an UPDATE never authorizes partially committing its other edits.
      if (parsingField != null && depth < 2 && input.length <= 2000) {
        final explicit = KeeperPendingClause.split(input, parsingField);
        final natural = explicit == null && active == null && depth == 0;
        final split =
            explicit ??
            (natural
                ? KeeperPendingClause.split(
                    input,
                    parsingField,
                    allowNatural: true,
                  )
                : null);
        if (split != null &&
            split.fragment.length <= 500 &&
            split.parent.length < input.length) {
          final partial = await _reply(
            history: const [],
            input: split.parent,
            localNow: localNow,
            stop: stop,
            depth: depth + 1,
            requireGroundedCreate: requireGroundedCreate || natural,
          );
          if (stop.isCancelled) {
            throw const FormatException('Запрос остановлен.');
          }
          final d = partial.draft;
          final k = d?.keeper;
          if (d != null &&
              k != null &&
              !k.locked &&
              !k.pending.containsKey(parsingField)) {
            return LocalReply(
              text: error.message,
              draft: _snapshot(
                d,
                k.next(
                  source: input,
                  pending: {...k.pending, parsingField: split.fragment},
                ),
              ),
            );
          }
        }
      }
      return propose(
        input,
        const {},
        active,
        localNow: localNow,
        attributeError: error.message,
        clarifyField: parsingField,
      );
    }
    String? onlyCategory;
    if (RegExp(
      r'^\s*(?:категория|раздел)(?=\s|[:=—–-])',
      caseSensitive: false,
    ).hasMatch(attrs.input)) {
      try {
        final c = KeeperSourceCategory.parse(attrs.input);
        if (c != null &&
            _metadataOnly(attrs.input.replaceRange(c.start, c.end, ''))) {
          onlyCategory = c.text;
        }
      } on FormatException catch (error) {
        return propose(
          input,
          const {},
          active,
          localNow: localNow,
          attributeError: error.message,
        );
      }
    }
    final exactMove = active?.keeper == null || active!.keeper!.paused
        ? null
        : _explicitScheduleEdit(attrs.input, active.keeper!, localNow);
    final extra = repeat != null || reminders != null;
    final isCompoundMove =
        exactMove != null &&
        (exactMove.day != null && exactMove.clock != null ||
            extra ||
            attrs.found ||
            onlyCategory != null);
    // Ordinary one-field moves belong to the existing contextual model
    // path: it receives the latest visible draft, handles a prior generic
    // rejected edit, and respects native cancellation. The finite direct
    // path is for compound or explicitly unresolved source-owned fields.
    final resolvingKnownField =
        exactMove != null &&
        active!.keeper!.unappliedEdit &&
        active.keeper!.clarifyField != null;
    if (isCompoundMove ||
        resolvingKnownField ||
        onlyCategory != null ||
        (attrs.found || extra) && _metadataOnly(attrs.input)) {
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
      KeeperReminderSpec? finalReminders;
      try {
        finalReminders = _reminders(reminders, active.keeper);
      } on FormatException catch (error) {
        return propose(
          input,
          const {},
          active,
          localNow: localNow,
          attributeError: error.message,
        );
      }
      final unresolved =
          active.keeper!.unappliedEdit &&
          !(active.keeper!.clarifyField == 'REMINDER' && reminders != null ||
              active.keeper!.clarifyField == 'REPEAT' && repeat != null ||
              active.keeper!.clarifyField == 'DATE' && exactMove?.day != null ||
              active.keeper!.clarifyField == 'TIME' &&
                  exactMove?.clock != null);
      final old = active.keeper!;
      // Do not infer over an unresolved explicit date or time. An empty
      // draft may use a uniquely specified first recurrence, same as CREATE.
      final (dk, tk) = _fillFromRule(
        repeat,
        localNow,
        exactMove?.day ?? old.dateKey,
        exactMove?.clock ?? old.timeKey,
        keepDate:
            exactMove?.day != null ||
            old.values.containsKey('DATE') ||
            old.clarifyField == 'DATE',
        keepTime:
            exactMove?.clock != null ||
            old.values.containsKey('TIME') ||
            old.clarifyField == 'TIME',
      );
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
            locked: unresolved,
            unappliedEdit: unresolved,
            energy: attrs.energy,
            reminderSpec: finalReminders,
            repeatRule: repeat,
            pending: {...old.pending}
              ..removeWhere(
                (key, _) =>
                    key == 'REPEAT' && repeat != null ||
                    key == 'REMINDER' && finalReminders != null,
              ),
            replaceSchedule: true,
            dateKey: dk,
            timeKey: tk,
            values: {
              ...active.keeper!.values,
              if (exactMove?.rawDay case final raw?) 'DATE': raw,
              if (exactMove?.rawClock case final raw?) 'TIME': raw,
              if (onlyCategory != null) 'CATEGORY': onlyCategory,
              if (attrs.priority case final p?)
                'PRIORITY': p.label.toLowerCase(),
            },
          ),
        ),
      );
    }
    late Map<Object?, Object?> result;
    final bridgeInput = attrs.input;
    try {
      final minimal = active == null
          ? ''
          : 'Черновик задачи: открыт. Требуется просмотр карточки.';
      var ran = false;
      for (final c in {context, minimal}) {
        if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
        try {
          result = await _predict(bridgeInput, c);
          ran = true;
          break;
        } on PlatformException catch (first) {
          if (first.code != 'input') rethrow;
        }
      }
      if (!ran) {
        // Only a proven new task and separate, validated literal list may be
        // projected. Free text is never truncated. Rebuild steps from original
        // source only after the native CREATE decision on the parent request.
        final projected = KeeperExplicitSteps.inferenceInput(bridgeInput);
        if (projected == null) throw PlatformException(code: 'input');
        if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
        result = await _predict(projected, minimal);
        if (result['intent'] != 'CREATE' ||
            result['decision'] != 'CREATE' ||
            result['authorization'] != 'NONE') {
          return propose(
            input,
            const {},
            active,
            localNow: localNow,
            attributeError:
                'Не смог однозначно определить новую задачу. Разделите название и подзадачи.',
          );
        }
        final spans = result['spans'];
        if (spans is! List) {
          throw const FormatException('Не удалось прочитать поля модели.');
        }
        for (final item in spans) {
          if (item is! Map || item['start'] is! int || item['end'] is! int) {
            throw const FormatException('Некорректное поле модели.');
          }
          final a = item['start'] as int, b = item['end'] as int;
          if (a < 0 ||
              b <= a ||
              b > projected.length ||
              projected.substring(a, b) != item['text'] ||
              bridgeInput.substring(a, b) != item['text']) {
            throw const FormatException(
              'Границы распознанного текста не совпали.',
            );
          }
        }
      }
    } on PlatformException catch (e) {
      if (e.code == 'input') {
        return propose(
          input,
          const {},
          active,
          localNow: localNow,
          attributeError:
              'Запись не поместилась в модель. Отправьте название и срок, затем подзадачи отдельно.',
        );
      }
      throw const FormatException(
        'Модель недоступна. Проверьте её в настройках помощника.',
      );
    }
    if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
    // One source-preserving second opinion only with no active draft. Do
    // not re-route contextual corrections, parser-owned clauses, or safety
    // decisions. Native CREATE/CREATE/NONE remains mandatory.
    if (depth == 0 &&
        active == null &&
        !requireGroundedCreate &&
        bridgeInput == input &&
        !attrs.found &&
        repeat == null &&
        reminders == null) {
      final retry = KeeperCreateRetry.prepare(bridgeInput, result, localNow);
      final alias = retry == null
          ? KeeperColloquialCue.prepare(bridgeInput, result)
          : null;
      if (retry != null || alias != null) {
        try {
          final second = await _predict(
            retry?.projected ?? alias!.projected,
            '',
          );
          if (stop.isCancelled) {
            throw const FormatException('Запрос остановлен.');
          }
          result =
              (retry != null
                  ? retry.accept(second)
                  : await alias!.acceptWithMorphology(
                      second,
                      localNow,
                      KeeperRuImperatives.contains,
                    )) ??
              result;
        } on PlatformException {
          // A successful original inference is still available. Failed
          // optional normalization cannot authorize a draft.
        }
      }
    }
    if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
    if (depth == 0 &&
        active != null &&
        !active.keeper!.paused &&
        bridgeInput == input &&
        !attrs.found &&
        repeat == null &&
        reminders == null &&
        KeeperDraftRoute.ordinaryHeads(result)) {
      final old = active.keeper!;
      // A clearly marked separate task may not overwrite the visible draft.
      // Independently ask the same model with zero inherited context; no
      // inferred title, extra call for arbitrary text, or fallback to UPDATE.
      final body = KeeperDraftRoute.newBody(input);
      if (body != null &&
          !(result['intent'] == 'CREATE' && result['decision'] == 'CREATE')) {
        if (body.isNotEmpty && body.length <= 200) {
          try {
            final second = await _predict(body, '');
            if (stop.isCancelled) {
              throw const FormatException('Запрос остановлен.');
            }
            if (KeeperDraftRoute.freshEvidence(body, second, localNow)) {
              final independent = propose(
                body,
                second,
                null,
                localNow: localNow,
                sourceInput: input,
              );
              final d = independent.draft;
              if (d != null &&
                  d.keeper != null &&
                  !d.keeper!.locked &&
                  !d.keeper!.needsTitle &&
                  d.keeper!.id != old.id &&
                  _groundedParentTitle(body, d.title, second['spans'])) {
                return independent;
              }
            }
          } on PlatformException {
            // Previous draft remains recoverable if this optional call fails.
          }
        }
        return LocalReply(
          text:
              'Не смог выделить отдельную задачу. Предыдущий черновик не изменён.',
          draft: _snapshot(active, old.next(locked: true, unappliedEdit: true)),
        );
      }
      // Two heads can disagree about a correction. Only a *whole* command
      // for one literal field on this visible draft can resolve that conflict.
      // This is a draft revision, never a saved-task lookup or transaction.
      if (!(result['intent'] == 'UPDATE' && result['decision'] == 'CORRECT') &&
          !old.locked &&
          !old.needsTitle &&
          old.pending.isEmpty) {
        final move =
            exactMove ??
            KeeperDraftRoute.namedSchedule(input, localNow, old.resolvedDate);
        if (move != null && (move.day == null) != (move.clock == null)) {
          final field = move.day != null ? 'DATE' : 'TIME';
          final raw = move.rawDay ?? move.rawClock!;
          final operand = raw
              .replaceFirst(
                RegExp(r'^(?:дат[ау]|время)\s*[:=]\s*', caseSensitive: false),
                '',
              )
              .trim();
          // A native span may exclude the syntactic preposition, but never
          // exclude part of the actual value or a second substantive word.
          final bare = operand.replaceFirst(
            RegExp(r'^(?:на|во?|к)\s+', caseSensitive: false),
            '',
          );
          final exact = KeeperDraftRoute.matchesOperand(
            input,
            result['spans'],
            field,
            operand,
          );
          final boundBare =
              bare != operand &&
              (field == 'DATE'
                  ? KeeperCalendar.dateKey(
                          bare,
                          localNow,
                          previous: old.resolvedDate,
                        ) ==
                        move.day
                  : KeeperCalendar.timeKey(bare) == move.clock) &&
              KeeperDraftRoute.matchesOperand(
                input,
                result['spans'],
                field,
                bare,
              );
          if (exact || boundBare) {
            return LocalReply(
              text: 'Уточнил одно поле черновика. Остальное не изменилось.',
              draft: _snapshot(
                active,
                old.next(
                  source: input,
                  replaceSchedule: true,
                  dateKey: move.day ?? old.dateKey,
                  timeKey: move.clock ?? old.timeKey,
                  values: {...old.values, field: operand},
                ),
              ),
            );
          }
        }
        if (KeeperExplicitStepEdit.looksLike(input)) {
          try {
            final e = KeeperExplicitStepEdit.parse(input);
            if (e?.kind == KeeperStepEditKind.add &&
                KeeperDraftRoute.matchesOperand(
                  input,
                  result['spans'],
                  'SUBTASK',
                  e!.after!,
                  start: e.ranges.single.start,
                )) {
              final checklist = e.apply(active.checklist);
              return LocalReply(
                text: 'Добавил один пункт в черновик. Проверьте карточку.',
                draft: TaskSuggestion(
                  title: active.title,
                  notes: active.notes,
                  localDue: active.localDue,
                  checklist: checklist,
                  keeper: old.next(source: input),
                ),
              );
            }
          } on FormatException {
            // Ambiguous or duplicate operands pass to the existing strict gate.
          }
        }
      }
      // If a task-looking prediction contradicts an explicit update command and
      // the source/slots did not prove the edit, do not create a spurious card.
      if (result['intent'] == 'CREATE' &&
          (KeeperExplicitStepEdit.looksLike(input) ||
              KeeperDraftRoute.mentionsScheduleEdit(input) ||
              RegExp(
                r'^\s*(?:перенеси(?:те)?|(?:измени(?:те)?|поменяй(?:те)?)\s+срок|(?:дат[ау]|время)\s*[:=])',
                caseSensitive: false,
              ).hasMatch(input))) {
        return LocalReply(
          text:
              'Не разобрал поправку. Текущий черновик оставлен без изменений.',
          draft: _snapshot(active, old.next(locked: true, unappliedEdit: true)),
        );
      }
    }
    if (requireGroundedCreate &&
        (result['intent'] != 'CREATE' ||
            result['decision'] != 'CREATE' ||
            result['authorization'] != 'NONE')) {
      return LocalReply(
        text: 'Не смог подтвердить новую задачу. Укажите её название отдельно.',
      );
    }
    if (active?.keeper?.pending.isNotEmpty == true &&
        result['intent'] == 'CREATE' &&
        !RegExp(
          r'^\s*(?:(?:пожалуйста|давай)[ ,]+)?(?:поставь|создай|добавь|запиши|запланируй)(?:те)?\s+(?:мне\s+)?(?:новую\s+)?задачу(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(input) &&
        result['authorization'] != 'CANCEL' &&
        result['decision'] != 'CANCEL' &&
        !_hold.hasMatch(keeperQuotedStructure(input) ?? input)) {
      final old = active!.keeper!;
      return LocalReply(
        text: 'Не разобрал уточнение. Оставил текущую карточку без изменений.',
        draft: _snapshot(
          active,
          old.next(locked: old.locked, unappliedEdit: old.unappliedEdit),
        ),
      );
    }
    if (absoluteAlarm != null &&
        (bridgeInput != absoluteAlarm.source ||
            !absoluteAlarm.ground(result))) {
      return LocalReply(
        text: 'Уточните действие, дату и точное время напоминания.',
      );
    }
    // Calendar.phrases excludes reminder-setting clauses. Mask only the
    // validated create-reminder prefix; all native UTF-16 ranges still point
    // at exactly the original title, date and time; retain full source below.
    final reply = propose(
      absoluteAlarm == null
          ? attrs.input
          : KeeperTimedAction.maskNominalHead(bridgeInput)!,
      result,
      active,
      localNow: localNow,
      sourceInput: input,
      parsedAttributes: attrs,
      parsedRepeat: repeat,
      parsedReminders:
          reminders ??
          (absoluteAlarm == null ? null : KeeperReminderEdit.atDue()),
    );
    if (requireGroundedCreate) {
      final d = reply.draft;
      if (d == null ||
          d.keeper == null ||
          d.keeper!.locked ||
          d.keeper!.needsTitle ||
          (d.keeper!.dateKey == null && d.keeper!.timeKey == null) ||
          !_groundedParentTitle(bridgeInput, d.title, result['spans'])) {
        return LocalReply(
          text:
              'Не смог выделить название и срок новой задачи. Укажите название отдельно.',
        );
      }
    }
    return reply;
  }

  static LocalReply _exampleReply(TaskSuggestion? active) {
    final old = active?.keeper;
    return LocalReply(
      text: 'Это пример фразы. Новую задачу не создавал.',
      draft: old == null
          ? null
          : _snapshot(
              active!,
              old.next(locked: old.locked, unappliedEdit: old.unappliedEdit),
            ),
    );
  }

  static LocalReply propose(
    String input,
    Map<Object?, Object?> result,
    TaskSuggestion? active, {
    DateTime? localNow,
    String? attributeError,
    String? clarifyField,
    String? sourceInput,
    KeeperTaskAttributes? parsedAttributes,
    RecurrenceRule? parsedRepeat,
    KeeperReminderEdit? parsedReminders,
  }) {
    if (KeeperDraftRoute.explicitExample(sourceInput ?? input)) {
      return _exampleReply(active);
    }
    final intent = result['intent'];
    // Rejected corrections create a current revision of the *unchanged*
    // proposal, never a partial save. An explicit hold/cancel is different:
    // neither another unknown utterance nor typed «да» releases that hold.
    TaskSuggestion? revisited({
      bool rejected = false,
      bool pause = false,
      String? field,
    }) {
      if (active == null) return null;
      final prior = active.keeper!;
      return TaskSuggestion(
        title: active.title,
        notes: active.notes,
        localDue: active.localDue,
        checklist: active.checklist,
        keeper: prior.next(
          locked: pause || rejected || prior.locked,
          clarifyField: field,
          unappliedEdit:
              !pause && !prior.paused && (rejected || prior.unappliedEdit),
        ),
      );
    }

    LocalReply lockedReply(String message, {String? field}) => LocalReply(
      text: message,
      draft: revisited(rejected: true, field: field),
    );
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
    ({String text, int start, int end})? quotedTitle;
    try {
      quotedTitle = KeeperSourceTitle.quotedLabel(noteMasked);
    } on FormatException catch (error) {
      return lockedReply(error.message);
    }
    final structuralInput = keeperQuotedStructure(noteMasked) ?? noteMasked;
    if (_hold.hasMatch(structuralInput)) {
      return LocalReply(
        text: 'Сохранение на паузе. Ничего не добавлено в план.',
        draft: revisited(pause: true),
      );
    }
    if (attributeError != null) {
      return lockedReply(attributeError, field: clarifyField);
    }
    // «Пока не знаю» is uncertainty, not a cancellation or a task title.
    // If the user also gives a concrete instruction, don't apply half of it.
    if (active != null &&
        RegExp(
          r'^\s*(?:я\s+)?пока\s+не\s+(?:знаю|решил[аи]?|определил(?:ся|ась|ись)|понял[аи]?|уверен[аы]?)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(structuralInput)) {
      return lockedReply('Хорошо, оставил прежние значения.');
    }
    final explicitScheduling = parsedRepeat != null || parsedReminders != null;
    if (active != null &&
        active.keeper?.needsTitle == true &&
        !active.keeper!.paused &&
        !KeeperExplicitStepEdit.looksLike(input) &&
        note == null) {
      final supplied = _titleResponse(input, intent);
      if (supplied != null) {
        KeeperReminderSpec? nextReminders;
        try {
          nextReminders = _reminders(parsedReminders, active.keeper);
        } on FormatException catch (error) {
          return lockedReply(error.message);
        }
        return LocalReply(
          text: 'Название уточнено. Проверьте карточку.',
          draft: TaskSuggestion(
            title: supplied,
            notes: active.notes,
            localDue: active.localDue,
            checklist: active.checklist,
            keeper: active.keeper!.next(
              needsTitle: false,
              repeatRule: parsedRepeat,
              reminderSpec: nextReminders,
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
    // Legacy callers may omit this marker. An actual, non-NONE marker can
    // never grant permission to create or edit an independent draft.
    if (result['authorization'] != null && result['authorization'] != 'NONE') {
      return lockedReply(
        'Запрос не подтверждает создание или правку черновика.',
      );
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
    bool inTitle(int start, int end) =>
        quotedTitle != null &&
        start >= quotedTitle.start &&
        end <= quotedTitle.end;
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
      if (inTitle(a, b)) continue;
      if (quotedTitle != null && a < quotedTitle.end && b > quotedTitle.start) {
        return lockedReply('Уточните границу названия и остальных полей.');
      }
      if (key == 'REMINDER' && KeeperReminderEdit.protectedSpan(input, a, b)) {
        continue;
      }
      if (key == 'REPEAT' && KeeperRepeatSpec.protectedSpan(input, a, b)) {
        continue;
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
      if (note != null ||
          parsedAttributes?.found == true ||
          explicitScheduling) {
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
          // The fully consumed single-edit grammar owns its wrapper. A
          // broad native TITLE covering the entire command does not mean
          // the user requested a rename. Keep every other conflicting
          // field strict, even when a native span happens to match.
          final wholeCommandTitle =
              item['label'] == 'TITLE' &&
              input.substring(a, b).trim() == input.trim();
          if (!wholeCommandTitle &&
              !edit.ranges.any((r) => a >= r.start && b <= r.end)) {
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
      if (inTitle(a, b)) continue;
      if (item['label'] == 'REMINDER' &&
          KeeperReminderEdit.protectedSpan(input, a, b)) {
        continue;
      }
      if (item['label'] == 'REPEAT' &&
          KeeperRepeatSpec.protectedSpan(input, a, b)) {
        continue;
      }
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
    final withLocation = explicit == null
        ? noteMasked
        : noteMasked.replaceRange(
            explicit.start,
            explicit.end,
            ' ' * (explicit.end - explicit.start),
          );
    KeeperSourceLocation? place;
    try {
      place = KeeperSourceLocation.parse(withLocation);
    } on FormatException catch (error) {
      return lockedReply(error.message);
    }
    final withoutPlace = place?.mask(withLocation) ?? withLocation;
    final withoutTitle = quotedTitle == null
        ? withoutPlace
        : withoutPlace.replaceRange(
            quotedTitle.start,
            quotedTitle.end,
            ' ' * (quotedTitle.end - quotedTitle.start),
          );
    ({String text, int start, int end})? category;
    try {
      category = KeeperSourceCategory.parse(withoutTitle);
    } on FormatException catch (err) {
      return lockedReply(err.message);
    }
    final parentInput = category == null
        ? withoutTitle
        : withoutTitle.replaceRange(
            category.start,
            category.end,
            ' ' * (category.end - category.start),
          );
    // Meta payloads are literal, even if they contain clocks/category names.
    for (final (start, end) in [
      if (place != null) (place.start, place.end),
      if (category != null) (category.start, category.end),
    ]) {
      for (final item in effectiveSpans) {
        final a = item['start'] as int, b = item['end'] as int;
        final name = item['label'] as String;
        if (a >= start && b <= end) {
          fields[name]?.remove(item['text']);
          if (fields[name]?.isEmpty == true) fields.remove(name);
        } else if (a < end && b > start) {
          return lockedReply(
            'Уточните границу места, категории и других полей.',
          );
        }
      }
    }
    if (category != null) {
      fields['CATEGORY'] = [category.text];
    } else if (fields.containsKey('CATEGORY')) {
      // A word in the request is not by itself a request to classify the
      // task (e.g. «рассчитать бюджет»). Legacy native evidence is accepted
      // only with a literal field marker immediately preceding that span.
      final licensed = <String>[];
      for (final item in effectiveSpans.where(
        (e) => e['label'] == 'CATEGORY',
      )) {
        final a = item['start'] as int, b = item['end'] as int;
        final name = item['text'] as String;
        if (parentInput.substring(a, b) != name) continue;
        final heading = parentInput.substring(0, a);
        if (!RegExp(
          r'(?:^|[\s,;])(?:категория|в категорию|в категории|раздел)\s*[:=—–-]?\s*$',
          caseSensitive: false,
        ).hasMatch(heading)) {
          continue;
        }
        if (!RegExp(
              r'^(?:работа|рабочая|рабочее|рабочий|уч[её]ба|учебная|учебное|личное|личная|личный)$',
              caseSensitive: false,
            ).hasMatch(name.trim()) &&
            !KeeperSourceCategory.licensesCustomNative(parentInput, a, b)) {
          continue;
        }
        licensed.add(name);
      }
      if (licensed.isEmpty) {
        fields.remove('CATEGORY');
      } else {
        fields['CATEGORY'] = licensed;
      }
    }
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
    // Native TITLE fragmentation can be recovered without changing intent.
    // Ordinary contiguous fragments keep the strict separator rule; a second
    // action requires a single source-proven date and clock plus a fully
    // consumed conjunction/comma grammar.
    if (!update &&
        quotedTitle == null &&
        fields['TITLE'] != null &&
        fields['TITLE']!.length > 1) {
      final joinedTitle = KeeperSourceTitle.joinNativeFragments(
        parentInput,
        effectiveSpans,
        fields['TITLE']!,
      );
      final coordinated =
          joinedTitle == null &&
              result['authorization'] == 'NONE' &&
              fields['DATE']?.length == 1 &&
              fields['TIME']?.length == 1 &&
              KeeperCalendar.dateKey(fields['DATE']!.single, now) != null &&
              KeeperCalendar.timeKey(fields['TIME']!.single) != null
          ? KeeperSourceTitle.joinScheduledActions(parentInput, effectiveSpans)
          : null;
      if (joinedTitle != null || coordinated != null) {
        fields['TITLE'] = [joinedTitle ?? coordinated!];
      }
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
        ).hasMatch(structuralInput) ||
        fields.containsKey('REMOVE_SUBTASK') ||
        fields.entries.any((e) => e.key != 'SUBTASK' && e.value.length != 1) ||
        (update &&
            !relativeEdit &&
            note == null &&
            place == null &&
            quotedTitle == null &&
            fields.keys.every((k) => k.startsWith('OLD_')))) {
      return lockedReply(
        'Поправка неоднозначна. Укажите одно итоговое значение.',
      );
    }
    if (update && quotedTitle != null) {
      fields['TITLE'] = [quotedTitle.text];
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
    final explicitTitle = !update
        ? quotedTitle?.text ?? _explicitParentTitle(parentInput)
        : null;
    var title =
        explicitTitle ??
        fields['TITLE']?.single ??
        (update ? active!.title : labeledTitle) ??
        '';
    final schedule = KeeperCalendar.phrases(
      parentInput,
      dateSpan: fields['DATE']?.single,
      timeSpan: fields['TIME']?.single,
      titleSpan: fields['TITLE']?.single,
      anchor: now,
      update: update,
    );
    if (!update && explicitTitle == null) {
      title =
          KeeperSourceTitle.recover(
            parentInput,
            modelTitle: fields['TITLE']?.single,
            date: schedule.date,
            time: schedule.time,
          ) ??
          title;
    }
    final needsTitle = title.trim().isEmpty;
    final old = update ? active!.keeper : null;
    KeeperReminderSpec? finalReminders;
    try {
      finalReminders = _reminders(parsedReminders, old);
    } on FormatException catch (error) {
      return lockedReply(error.message);
    }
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
    var dk = schedule.attemptedDate
        ? KeeperCalendar.dateKey(
            schedule.date,
            now,
            previous: old?.resolvedDate,
          )
        : old?.dateKey;
    var tk = schedule.attemptedTime
        ? KeeperCalendar.timeKey(schedule.time)
        : old?.timeKey;
    (dk, tk) = _fillFromRule(
      parsedRepeat,
      now,
      dk,
      tk,
      keepDate: schedule.attemptedDate,
      keepTime: schedule.attemptedTime,
    );
    // A proposed schedule edit is atomic at draft level. If any attempted
    // temporal value is unresolved, do not clear a prior absolute key, replace
    // its source fields, or partially apply another proposed change.
    if (update &&
        ((schedule.attemptedDate && dk == null) ||
            (schedule.attemptedTime && tk == null))) {
      final dateUnknown = schedule.attemptedDate && dk == null;
      return lockedReply(
        dateUnknown
            ? 'Какую точную дату поставить?'
            : 'На какое точное время поставить задачу?',
        field: dateUnknown ? 'DATE' : 'TIME',
      );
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
    final location = place?.text;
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
    if (category == null &&
        location != null &&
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
    if (category == null &&
        explicitTitle != null &&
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
    if (checklist.length > 24 ||
        checklist.any((step) => step.trim().isEmpty || step.length > 200) ||
        title.length > 200) {
      return lockedReply(
        'Сократите название до 200 символов и список до 24 подзадач.',
      );
    }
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
      checklist: checklist,
      keeper: update
          ? active!.keeper!.next(
              source: sourceInput ?? input,
              energy: parsedAttributes?.energy,
              repeatRule: parsedRepeat,
              reminderSpec: finalReminders,
              replaceRepeat: fields.containsKey('REPEAT'),
              replaceReminders: fields.containsKey('REMINDER'),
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
              repeatRule: parsedRepeat,
              reminderSpec: finalReminders,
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
          : dk == null
          ? 'На какую дату поставить задачу? Остальное уже в карточке.'
          : tk == null
          ? 'На какое время поставить задачу?'
          : update
          ? 'Предлагаю новую редакцию черновика. Проверьте изменения.'
          : 'Проверьте, правильно ли я разобрал вашу запись.',
      draft: d,
    );
  }

  static bool _metadataOnly(String text) =>
      RegExp(r'^\s*[,;.!\s]*$').hasMatch(text);

  static String _removeReminder(String input, KeeperReminderEdit reminders) {
    final ranges = [...reminders.ranges]
      ..sort((a, b) => a.start.compareTo(b.start));
    // Keep literal content on either side byte-for-byte, consuming only a
    // redundant neighbouring separator introduced by removing this clause.
    var result = input;
    for (final r in ranges.reversed) {
      var start = r.start, end = r.end;
      final left = result.substring(0, start);
      final right = result.substring(end);
      final l = RegExp(r'[,;][ 	]*$').firstMatch(left);
      final next = RegExp(r'^[ 	]*[,;]').firstMatch(right);
      if (l != null && (right.trim().isEmpty || next != null)) start = l.start;
      if (left.trim().isEmpty && next != null) end += next.end;
      result = '${result.substring(0, start)} ${result.substring(end)}';
    }
    return result.trim();
  }

  static KeeperReminderSpec? _reminders(
    KeeperReminderEdit? edit,
    KeeperFields? previous,
  ) {
    if (edit == null) return null;
    var prior = previous?.reminderSpec;
    final raw = previous?.values['REMINDER'];
    if (prior == null && raw != null) {
      final old = KeeperReminderSpec.legacyMinutes(raw);
      if (old != null) prior = KeeperReminderSpec(old < 0 ? [] : [old]);
    }
    return edit.apply(prior);
  }

  // A finite two-field form, not a free-text parser: consume the whole
  // utterance, accept exactly one split into two valid operands, and never
  // infer a new item, date, time or authorization from an arbitrary noun.
  static ({String? day, String? clock, String? rawDay, String? rawClock})?
  _explicitScheduleEdit(String raw, KeeperFields old, DateTime now) {
    var s = raw.trim().replaceFirst(RegExp(r'[.!]$'), '').trim();
    if (s.isEmpty ||
        s.length > 150 ||
        RegExp(
          r'[?«»"“”]|(?:^|\s)(?:не|нет|или|либо|примерно|около)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(s)) {
      return null;
    }
    final verb = RegExp(
      r'^(?:перенеси(?:те)?(?:\s+(?:задачу|срок))?|измени(?:те)?\s+срок|поменяй(?:те)?\s+срок)\s+',
      caseSensitive: false,
    ).firstMatch(s);
    final labelled = RegExp(
      r'^(?:дат[ау]|время)\s*[:=]',
      caseSensitive: false,
    ).hasMatch(s);
    if (verb != null) s = s.substring(verb.end);
    if (verb == null &&
        !labelled &&
        old.resolvedDate != null &&
        old.resolvedTime != null &&
        old.clarifyField != 'DATE' &&
        old.clarifyField != 'TIME') {
      return null;
    }
    String? day(String t) => KeeperCalendar.dateKey(
      t.replaceFirst(RegExp(r'^дат[ау]\s*[:=]\s*', caseSensitive: false), ''),
      now,
      previous: old.resolvedDate,
    );
    String? clock(String t) => KeeperCalendar.timeKey(
      t.replaceFirst(RegExp(r'^время\s*[:=]\s*', caseSensitive: false), ''),
    );
    final found =
        <({String? day, String? clock, String? rawDay, String? rawClock})>[];
    for (final sep in RegExp(r'\s*[,;]\s*|\s+(?:и\s+)?').allMatches(s)) {
      final left = s.substring(0, sep.start).trim(),
          right = s.substring(sep.end).trim();
      if (left.isEmpty || right.isEmpty) continue;
      final d = day(left), t = clock(right);
      if (d != null && t != null) {
        found.add((day: d, clock: t, rawDay: left, rawClock: right));
      }
      final reverseDay = day(right), reverseTime = clock(left);
      if (reverseDay != null && reverseTime != null) {
        found.add((
          day: reverseDay,
          clock: reverseTime,
          rawDay: right,
          rawClock: left,
        ));
      }
    }
    if (found.length == 1) return found.single;
    if (found.isNotEmpty || (verb == null && !labelled)) return null;
    final d = day(s), t = clock(s);
    if ((d == null) == (t == null)) return null;
    return (
      day: d,
      clock: t,
      rawDay: d == null ? null : s,
      rawClock: t == null ? null : s,
    );
  }

  static bool _groundedParentTitle(String source, String title, Object? spans) {
    final t = title.trim();
    if (t.length < 3 ||
        t.length > 200 ||
        !RegExp(r'[а-яё]{2}', caseSensitive: false).hasMatch(t) ||
        !RegExp(
          '(?<![а-яёa-z0-9])${RegExp.escape(t)}(?![а-яёa-z0-9])',
          caseSensitive: false,
        ).hasMatch(source)) {
      return false;
    }
    // Explicit, meaningful action or exact native TITLE already provenance-
    // checked in propose(). Never accept an absent/guessed fallback name.
    return RegExp(
          r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)(?:\s|$)',
          caseSensitive: false,
        ).hasMatch(t) ||
        (spans is List &&
            spans.any(
              (x) =>
                  x is Map &&
                  x['label'] == 'TITLE' &&
                  x['text'] is String &&
                  (x['text'] as String).trim().toLowerCase() == t.toLowerCase(),
            ));
  }

  static final _disableSignalsKeepTask = RegExp(
    r'^(?:(?:убери|отключи|выключи|удали|сними|отмени)\s+(?:(?:все|оба)\s+)?(?:напоминани[ея]|сигналы|уведомления)|без напоминаний|не напоминай)\s*[,;]\s*(?:(?:а|но)\s+)?(?:(?:оставь\s+(?:саму\s+)?задачу|(?:саму\s+)?задачу\s+оставь)(?:\s+(?:без изменений|как есть))?|(?:саму\s+)?задачу\s+не (?:меняй|трогай|удаляй)|не (?:меняй|трогай|удаляй)\s+(?:саму\s+)?задачу)[.!]?$',
    caseSensitive: false,
  );

  static final _confusion = RegExp(
    r'^(?:(?:ну|эм|хм)[, ]+)?(?:(?:я|что-то)\s+){0,2}(?:пока\s+)?(?:не\s+(?:понял[аи]?|понимаю|знаю|уверен[аы]?|разобрал(?:ся|ась|ись)|разобрал[аи]?|решил[аи]?))(?:\s+(?:пока|пока что))?(?:\s*[,]?\s+(?:что|как)\s+(?:(?:здесь|тут|это)\s+)?(?:уточнить|изменить|менять|исправить|делать|выбрать|поправить))?[.!?…]*$',
    caseSensitive: false,
  );

  static final _hold = RegExp(
    r'(?<![а-яё])(?:не сохраняй(?:те)?|не надо сохранять|не подтверждаю|не (?:трогай(?:те)?|меняй(?:те)?|изменяй(?:те)?|добавляй(?:те)?|удаляй(?:те)?|убирай(?:те)?|заменяй(?:те)?|записывай(?:те)?)|ничего не (?:делай|меняй|добавляй|удаляй|записывай)|оставь(?:те)? (?:вс[её] )?как есть|не (?:надо|нужно) (?:менять|добавлять|удалять|убирать|заменять|записывать|сохранять))(?![а-яё])',
    caseSensitive: false,
  );
  // Only an explicitly bounded local negative + one recognized draft field
  // operation is a field guard. Never turn a global hold into permission.
  static ({String field, String action})? _keepScheduleField(String input) {
    final m = RegExp(
      r'^\s*(?:(?:не трогай|не меняй|не изменяй)\s+(время|дату)|(время|дату)\s+(?:не трогай|не меняй|не изменяй))\s*[,;]\s*(?:а\s+)?(.+)\s*$',
      caseSensitive: false,
    ).firstMatch(input);
    if (m == null) return null;
    final rest = m[3]!.trim();
    if (_hold.hasMatch(rest) ||
        RegExp(
          r'[?!]|(?:^|\s)(?:не|или|либо|кроме|если|отмени|отмена|удали|сохрани)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(rest)) {
      return null;
    }
    if (!RegExp(
      r'^(?:(?:добавь|поставь|поменяй|измени|включи|установи)\s+(?:(?:второе|первое|два)\s+)?(?:напоминани[ея]|приоритет|уровень энергии|расход энергии|повтор)|напомни\s+за|приоритет\s*[:=]|(?:энергия|расход энергии)\s*[:=]|(?:второе|первое)\s+напоминание|без повтор(?:ов|а)|добавь подзадачу)(?![а-яё])',
      caseSensitive: false,
    ).hasMatch(rest)) {
      return null;
    }
    return (
      field: (m[1] ?? m[2])!.toLowerCase() == 'время' ? 'TIME' : 'DATE',
      action: rest,
    );
  }

  static TaskSuggestion _snapshot(TaskSuggestion d, KeeperFields k) =>
      TaskSuggestion(
        title: d.title,
        notes: d.notes,
        localDue: d.localDue,
        checklist: d.checklist,
        keeper: k,
      );

  static LocalReply? _answerPending(
    TaskSuggestion d,
    String input,
    DateTime now,
  ) {
    final old = d.keeper!;
    // If more than one field is open, a bare number/unit cannot choose one.
    final tag = old.pending.keys.first;
    if (old.pending.length != 1) return null;
    final literal = KeeperPendingClause.answer(tag, old.pending[tag]!, input);
    if (literal == null) return null;
    try {
      RecurrenceRule? rule;
      KeeperReminderSpec? signals;
      if (tag == 'REPEAT') {
        final parsed = KeeperRepeatSpec.parse(literal, localNow: now);
        if (parsed.error != null ||
            parsed.rule == null ||
            !_metadataOnly(parsed.input)) {
          return null;
        }
        rule = parsed.rule;
      } else {
        final edit = KeeperReminderEdit.parse(literal);
        if (edit == null || !_metadataOnly(edit.mask(literal))) return null;
        signals = _reminders(edit, old);
      }
      final (dk, tk) = _fillFromRule(
        rule,
        now,
        old.dateKey,
        old.timeKey,
        keepDate: old.values.containsKey('DATE') || old.clarifyField == 'DATE',
        keepTime: old.values.containsKey('TIME') || old.clarifyField == 'TIME',
      );
      final next = old.next(
        source: input,
        pending: Map.of(old.pending)..remove(tag),
        repeatRule: rule,
        reminderSpec: signals,
        replaceSchedule: true,
        dateKey: dk,
        timeKey: tk,
        locked: old.unappliedEdit && old.clarifyField != tag,
        unappliedEdit: old.unappliedEdit && old.clarifyField != tag,
      );
      return LocalReply(
        text: 'Уточнение принято. Проверьте карточку.',
        draft: _snapshot(d, next),
      );
    } on FormatException {
      return null;
    }
  }

  static (String?, String?) _fillFromRule(
    RecurrenceRule? rule,
    DateTime now,
    String? dk,
    String? tk, {
    required bool keepDate,
    required bool keepTime,
  }) {
    if (!keepDate && dk == null && rule != null) {
      final seed = keeperFirstSlot(
        rule,
        now,
        knownTime: tk == null ? null : KeeperCalendar.time(tk),
      );
      if (seed != null) {
        dk = KeeperCalendar.dayKey(seed);
        if (!keepTime && tk == null) {
          tk =
              '${seed.hour.toString().padLeft(2, '0')}:${seed.minute.toString().padLeft(2, '0')}';
        }
      } else if (rule.startDate != null) {
        dk = KeeperCalendar.dayKey(rule.startDate!);
      }
    }
    if (!keepTime && tk == null && rule?.timesOfDay.isNotEmpty == true) {
      final slots = [...rule!.timesOfDay]
        ..sort((a, b) => a.format24.compareTo(b.format24));
      // If the date is explicit, never substitute a different date. Pick the
      // earliest stated wall time still available on that date, if any.
      final day = dk == null ? null : DateTime.tryParse(dk);
      final suitable = day == null
          ? slots.firstOrNull
          : slots.where((slot) {
              final wall = DateTime(
                day.year,
                day.month,
                day.day,
                slot.hour,
                slot.minute,
              );
              return wall.hour == slot.hour &&
                  wall.minute == slot.minute &&
                  wall.isAfter(now);
            }).firstOrNull;
      if (suitable != null) tk = KeeperCalendar.clockKey(suitable);
    }
    return (dk, tk);
  }

  // A contextual answer is accepted only for an unresolved field in the
  // latest current draft, never as a standalone action or a save command.
  static LocalReply? _fillMissing(
    TaskSuggestion? active,
    String input,
    DateTime now,
  ) {
    final old = active?.keeper;
    if (old == null || old.paused || old.needsTitle) return null;
    final text = input.trim();
    if (text.isEmpty || text.length > 80) return null;
    final day = old.resolvedDate == null || old.clarifyField == 'DATE'
        ? KeeperCalendar.dateKey(text, now, previous: null)
        : null;
    final clock =
        day == null && (old.resolvedTime == null || old.clarifyField == 'TIME')
        ? KeeperCalendar.timeKey(text)
        : null;
    if (day == null && clock == null) return null;
    // In particular bare digits before the date question are ambiguous.
    if (day == null && old.resolvedDate == null) return null;
    final answered =
        day != null && old.clarifyField == 'DATE' ||
        clock != null && old.clarifyField == 'TIME';
    final next = old.next(
      source: input,
      replaceSchedule: true,
      dateKey: day ?? old.dateKey,
      timeKey: clock ?? old.timeKey,
      values: {
        ...old.values,
        if (day != null) 'DATE': text,
        if (clock != null) 'TIME': text,
      },
      locked: old.unappliedEdit && !answered,
      unappliedEdit: old.unappliedEdit && !answered,
    );
    return LocalReply(
      text: next.resolvedTime == null
          ? 'На какое время поставить задачу?'
          : 'Срок уточнён. Проверьте карточку.',
      draft: TaskSuggestion(
        title: active!.title,
        notes: active.notes,
        checklist: active.checklist,
        keeper: next,
      ),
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
