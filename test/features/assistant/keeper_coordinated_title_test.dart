import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

const _prefix = 'Завтра в 10:20 ';
final _now = DateTime(2026, 12, 31, 6);
Map<Object?, Object?> _native(
  String source,
  String first,
  String second, {
  String intent = 'CREATE',
  String decision = 'CREATE',
  String authorization = 'NONE',
}) => {
  'intent': intent,
  'decision': decision,
  'authorization': authorization,
  'spans': [
    for (final (label, text) in [
      ('DATE', 'Завтра'),
      ('TIME', '10:20'),
      ('TITLE', first),
      ('TITLE', second),
    ])
      {
        'label': label,
        'start': source.indexOf(text),
        'end': source.indexOf(text) + text.length,
        'text': text,
      },
  ],
};

void main() {
  test(
    'two native action fragments with a single complete schedule preserve the literal title',
    () {
      for (final (title, first, second) in [
        (
          'сверить накладные и подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные и подписать отчёт',
          'сверить накладные и',
          'подписать отчёт',
        ),
        (
          'отнесите документы, забрать квитанцию',
          'отнесите документы',
          'забрать квитанцию',
        ),
        (
          'подготовить стенд, проверить датчики',
          'подготовить стенд',
          'проверить датчики',
        ),
      ]) {
        final source = '$_prefix$title.';
        final card = KeeperLiteModel.propose(
          source,
          _native(source, first, second),
          null,
          localNow: _now,
        ).draft;
        expect(card?.title, title, reason: source);
        expect(card?.keeper?.dateKey, '2027-01-01');
        expect(card?.keeper?.timeKey, '10:20');
        expect(card?.checklist, isEmpty);
        expect(card?.keeper?.locked, false);
      }
    },
  );

  test(
    'coordinated recovery must not consume alternatives, separate tasks, uncertainty, or unparsed text',
    () {
      for (final (title, first, second) in [
        (
          'сверить накладные или подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные; подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные, подписать отчёт в 11:30',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные, не подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'две задачи: сверить накладные, подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные, подписать отчёт отдельно',
          'сверить накладные',
          'подписать отчёт',
        ),
        (
          'сверить накладные и ещё подписать отчёт',
          'сверить накладные',
          'подписать отчёт',
        ),
      ]) {
        final source = '$_prefix$title.';
        final card = KeeperLiteModel.propose(
          source,
          _native(source, first, second),
          null,
          localNow: _now,
        ).draft;
        expect(card, isNull, reason: source);
      }
    },
  );

  test(
    'new source cannot convert a native UPDATE or CANCEL into a new card',
    () {
      const source = 'Завтра в 10:20 сверить накладные и подписать отчёт.';
      final active = TaskSuggestion(
        title: 'Прежний план',
        keeper: KeeperFields(
          id: 'unchanged',
          source: 'Прежний план',
          values: {'DATE': 'сегодня', 'TIME': '08:00'},
          dateKey: '2026-12-31',
          timeKey: '08:00',
        ),
      );
      for (final (intent, decision, authorization) in [
        ('UPDATE', 'CREATE', 'NONE'),
        ('CREATE', 'CANCEL', 'CANCEL'),
      ]) {
        final response = KeeperLiteModel.propose(
          source,
          _native(
            source,
            'сверить накладные',
            'подписать отчёт',
            intent: intent,
            decision: decision,
            authorization: authorization,
          ),
          active,
          localNow: _now,
        );
        expect(response.draft?.title, 'Прежний план');
        expect(response.draft?.keeper?.id, 'unchanged');
        expect(response.draft?.keeper?.dateKey, '2026-12-31');
        expect(response.draft?.keeper?.timeKey, '08:00');
        expect(response.draft?.keeper?.locked, true);
      }
    },
  );
}
