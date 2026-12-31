import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_create_retry.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

final _now = DateTime(2026, 12, 30, 6);
Map<Object?, Object?> _prediction(
  String source,
  String intent,
  String decision,
  List<(String, String)> slots, {
  String authorization = 'NONE',
}) => {
  'intent': intent,
  'decision': decision,
  'authorization': authorization,
  'spans': [
    for (final (label, text) in slots)
      {
        'label': label,
        'start': source.indexOf(text),
        'end': source.indexOf(text) + text.length,
        'text': text,
      },
  ],
};

class _Bridge extends KeeperBridge {
  _Bridge(this.answer);
  final Map<Object?, Object?> Function(String, String) answer;
  final calls = <(String, String)>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    calls.add((text, context));
    return answer(text, context);
  }
}

void main() {
  test(
    'source retry uses exact spans from independent CREATE and preserves full title including emoji',
    () async {
      const text = 'задача: забрать документы 📦';
      final bridge = _Bridge(
        (s, c) => s == text
            ? _prediction(s, 'HELP', 'OTHER', [])
            : _prediction(s, 'CREATE', 'CREATE', [
                ('TITLE', 'забрать документы'),
              ]),
      );
      final d = (await KeeperLiteModel(bridge).reply(
        history: [],
        input: text,
        localNow: _now,
        stop: ChatStopToken(),
      )).draft!;
      expect(d.title, 'забрать документы 📦');
      expect(d.keeper!.source, text);
      expect(d.keeper!.dateKey, isNull);
      expect(d.keeper!.timeKey, isNull);
      expect(KeeperReview.forSuggestion(d).canQuickSave(_now), false);
      expect(bridge.calls, [
        (text, ''),
        ('Создай задачу забрать документы 📦', ''),
      ]);
    },
  );
  test(
    'date-first source only reroutes after exact independent native confirmation; saved history stays immutable',
    () async {
      const text = '31 декабря Проверить генератор в 21:00';
      const slots = [
        ('DATE', '31 декабря'),
        ('TITLE', 'Проверить генератор'),
        ('TIME', '21:00'),
      ];
      final previous = TaskSuggestion(
        title: 'Прежний план',
        keeper: KeeperFields(
          id: 'old',
          source: 'Прежний план',
          values: {'DATE': 'сегодня', 'TIME': '08:00'},
          dateKey: '2026-12-30',
          timeKey: '08:00',
        ),
      );
      final bridge = _Bridge(
        (s, c) => _prediction(
          s,
          s == text ? 'UPDATE' : 'CREATE',
          s == text ? 'CORRECT' : 'CREATE',
          slots,
        ),
      );
      final d = (await KeeperLiteModel(bridge).reply(
        history: [
          ChatTurn(
            id: 'old',
            input: '',
            kind: ChatTurnKind.reply,
            draft: previous,
            saved: true,
          ),
        ],
        input: text,
        localNow: _now,
        stop: ChatStopToken(),
      )).draft!;
      expect(d.title, 'Проверить генератор');
      expect(d.keeper!.id, isNot('old'));
      expect(d.keeper!.source, text);
      expect(d.keeper!.dateKey, '2026-12-31');
      expect(d.keeper!.timeKey, '21:00');
      expect(previous.keeper!.dateKey, '2026-12-30');
      expect(bridge.calls.length, 2);
      expect(bridge.calls.every((c) => c.$2.isEmpty), true);
    },
  );
  test(
    'no retry inside active draft, even with full native title and valid schedule',
    () async {
      const text = '31 декабря Проверить генератор в 21:00';
      final previous = TaskSuggestion(
        title: 'Прежний план',
        keeper: KeeperFields(
          id: 'old',
          source: 'Прежний план',
          values: {'DATE': 'сегодня', 'TIME': '08:00'},
          dateKey: '2026-12-30',
          timeKey: '08:00',
        ),
      );
      final bridge = _Bridge(
        (s, c) => _prediction(s, 'UPDATE', 'CORRECT', [
          ('DATE', '31 декабря'),
          ('TITLE', 'Проверить генератор'),
          ('TIME', '21:00'),
        ]),
      );
      final d = (await KeeperLiteModel(bridge).reply(
        history: [
          ChatTurn(
            id: 'old',
            input: '',
            kind: ChatTurnKind.reply,
            draft: previous,
          ),
        ],
        input: text,
        localNow: _now,
        stop: ChatStopToken(),
      )).draft!;
      expect(d.keeper!.id, 'old');
      expect(bridge.calls.length, 1);
      expect(bridge.calls.single.$2, isNotEmpty);
    },
  );
  test(
    'gates reject true correction, identity, alternatives, conditions, multiple and quoted commands',
    () {
      for (final title in [
        'перенести встречу',
        'изменить время',
        'исправить задачу',
        'позвонить или написать',
        'не сохранять',
        'позвонить ему',
        'выполнить эту задачу',
        'расскажи о себе',
        'позвонить маме?',
        'позвонить, если можно',
        'позвонить «задача»',
        'позвонить; написать',
      ]) {
        final text = '31 декабря $title в 21:00';
        expect(
          KeeperCreateRetry.prepare(
            text,
            _prediction(text, 'UPDATE', 'CORRECT', [
              ('DATE', '31 декабря'),
              ('TITLE', title),
              ('TIME', '21:00'),
            ]),
            _now,
          ),
          isNull,
          reason: text,
        );
      }
      for (final text in [
        'задача: кто ты?',
        'задача: не сохраняй',
        'задача: отменить встречу',
        'задача: удалить старую задачу',
        'задача: позвонить или написать',
        'задача: позвонить завтра',
        'задача: позвонить, задача: написать',
      ]) {
        expect(
          KeeperCreateRetry.prepare(
            text,
            _prediction(text, 'HELP', 'OTHER', []),
            _now,
          ),
          isNull,
          reason: text,
        );
      }
      const text = '31 декабря Проверить генератор в 21:00';
      expect(
        KeeperCreateRetry.prepare(
          text,
          _prediction(text, 'UPDATE', 'CORRECT', [
            ('DATE', '31 декабря'),
            ('TIME', '21:00'),
          ]),
          _now,
        ),
        isNull,
      );
      expect(
        KeeperCreateRetry.prepare(
          text,
          _prediction(text, 'UPDATE', 'CORRECT', [
            ('DATE', '31 декабря'),
            ('TITLE', 'генератор'),
            ('TIME', '21:00'),
          ]),
          _now,
        ),
        isNull,
      );
      expect(
        KeeperCreateRetry.prepare(
          text,
          _prediction(text, 'CANCEL', 'CANCEL', [], authorization: 'CANCEL'),
          _now,
        ),
        isNull,
      );
    },
  );
  test(
    'second opinion rejects changed schedule, truncated title, missing span and synthetic wrapper',
    () {
      const text = '31 декабря Проверить генератор в 21:00';
      final r = KeeperCreateRetry.prepare(
        text,
        _prediction(text, 'UPDATE', 'CORRECT', [
          ('DATE', '31 декабря'),
          ('TITLE', 'Проверить генератор'),
          ('TIME', '21:00'),
        ]),
        _now,
      )!;
      for (final slots in [
        [('DATE', '31 декабря'), ('TITLE', 'генератор'), ('TIME', '21:00')],
        [('DATE', '31 декабря'), ('TITLE', 'Проверить генератор')],
        [
          ('DATE', '31 декабря'),
          ('TITLE', 'Создай задачу 31 декабря Проверить генератор'),
          ('TIME', '21:00'),
        ],
      ]) {
        expect(
          r.accept(_prediction(r.projected, 'CREATE', 'CREATE', slots)),
          isNull,
        );
      }
      expect(
        r.accept(
          _prediction(r.projected, 'CREATE', 'CORRECT', [
            ('DATE', '31 декабря'),
            ('TITLE', 'Проверить генератор'),
            ('TIME', '21:00'),
          ]),
        ),
        isNull,
      );
    },
  );
}
