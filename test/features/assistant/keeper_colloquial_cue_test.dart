import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_colloquial_cue.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

const _none = {
  'intent': 'OTHER',
  'decision': 'OTHER',
  'authorization': 'NONE',
  'spans': [],
};
final _now = DateTime(2026, 12, 31, 10);
Map<String, Object?> _create(String text, String title) {
  final fields = {'TITLE': title, 'DATE': 'завтра', 'TIME': '15:30'};
  return {
    'intent': 'CREATE',
    'decision': 'CREATE',
    'authorization': 'NONE',
    'spans': [
      for (final entry in fields.entries)
        if (text.contains(entry.value))
          {
            'label': entry.key,
            'text': entry.value,
            'start': text.indexOf(entry.value),
            'end': text.indexOf(entry.value) + entry.value.length,
          },
    ],
  };
}

class _Bridge extends KeeperBridge {
  _Bridge(this.reply);
  final Map<Object?, Object?> Function(String, int) reply;
  final inputs = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    inputs.add(text);
    return reply(text, inputs.length);
  }
}

void main() {
  test('whole, finite positive task cue only; preserve nouns after cue', () {
    for (final head in [
      'Кинь в список дел',
      'Закинь в план',
      'впиши в планы',
      'забрось в тудушку',
      'добавь таск',
      'Запиши мне задачку',
      'закинь таску',
      'Таска:',
      'Задачка —',
    ]) {
      final text = '$head отнести торт';
      expect(KeeperColloquialCue.prepare(text, _none)?.body, 'отнести торт');
    }
    for (final text in [
      'днюха у мамы',
      'он сказал: закинь таску позвонить',
      'Закинь файл',
      'Не закинь в план позвонить',
      'таска важная',
      'Закинь таску: позвонить или зайти',
      'Закинь таску: не звонить',
      'Запиши таску: «позвонить»',
      'Закинь таску: может, позвонить',
      'Закинь в план: перенеси звонок',
      'Закинь таску: если позвонит',
      'Закинь таску: купить торт, напомни за час',
    ]) {
      expect(KeeperColloquialCue.prepare(text, _none), isNull, reason: text);
    }
  });
  test(
    'model-confirmed optional alias, exact lexical body/UTF16, real typed review',
    () async {
      for (final source in [
        'Закинь таску: переслать макет 🧵 Лёше завтра в 15:30',
        'Впиши в планы завтра в 15:30 переслать макет 🧵 Лёше',
      ]) {
        final bridge = _Bridge(
          (s, n) => n == 1 ? _none : _create(s, 'переслать макет 🧵 Лёше'),
        );
        final draft = (await KeeperLiteModel(bridge).reply(
          history: [],
          input: source,
          localNow: _now,
          stop: ChatStopToken(),
        )).draft!;
        expect(bridge.inputs.length, 2);
        expect(draft.title, 'переслать макет 🧵 Лёше');
        expect(draft.keeper!.source, source);
        expect(draft.keeper!.dateKey, '2027-01-01');
        expect(draft.keeper!.timeKey, '15:30');
        expect(KeeperReview.forSuggestion(draft).canQuickSave(_now), isTrue);
      }
    },
  );
  test(
    'native successful first inference not repeated and raw choices cannot authorize new card',
    () async {
      final source = 'Закинь таску: забрать торт завтра в 15:30';
      final strong = _Bridge((s, _) => _create(s, 'забрать торт'));
      final draft = (await KeeperLiteModel(strong).reply(
        history: [],
        input: source,
        localNow: _now,
        stop: ChatStopToken(),
      )).draft!;
      expect(strong.inputs, [source]);
      expect(draft.title, 'забрать торт');
      for (final pair in [
        ('CONFIRM', 'OTHER'),
        ('CANCEL', 'CANCEL'),
        ('CREATE', 'CANCEL'),
      ]) {
        expect(
          KeeperColloquialCue.prepare(source, {
            ..._none,
            'intent': pair.$1,
            'decision': pair.$2,
          }),
          isNull,
        );
      }
      for (final bad in [
        {'label': 'LOCATION', 'text': 'торт', 'start': 0, 'end': 4},
        {'label': 'TITLE', 'text': 'торт', 'start': 0, 'end': 4},
        {'label': 'TITLE', 'text': 'торт', 'start': -1, 'end': 4},
      ]) {
        expect(
          KeeperColloquialCue.prepare(source, {
            ..._none,
            'spans': [bad],
          }),
          isNull,
        );
      }
      final alias = KeeperColloquialCue.prepare(source, _none)!;
      for (final p in [
        {..._create(alias.projected, 'забрать торт'), 'decision': 'CORRECT'},
        {
          ..._create(alias.projected, 'забрать торт'),
          'authorization': 'CONFIRM',
        },
        _create(alias.projected, 'забрать'),
        _create(alias.projected, 'Создай задачу'),
        _create(alias.projected, 'торт'),
      ]) {
        expect(alias.accept(p, _now), isNull);
      }
    },
  );
  test('never retry slang against an active draft', () async {
    final history = [
      ChatTurn(
        id: 'turn',
        input: '',
        kind: ChatTurnKind.reply,
        draft: TaskSuggestion(
          title: 'Прежний план',
          keeper: KeeperFields(source: 'Прежний план', values: {}),
        ),
      ),
    ];
    final bridge = _Bridge((s, n) => _none);
    await KeeperLiteModel(bridge).reply(
      history: history,
      input: 'Закинь таску забрать торт завтра в 15:30',
      localNow: _now,
      stop: ChatStopToken(),
    );
    expect(bridge.inputs.length, 1);
  });
}
