import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';

final class _Limit extends KeeperBridge {
  _Limit(this.input, {this.replyAuth = 'NONE', this.hideSpan = false});
  final String input;
  final String? replyAuth;
  final bool hideSpan;
  final history = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    history.add(text);
    if (text == input) {
      throw PlatformException(
        code: 'input',
        message: 'Input exceeds 128 tokens',
      );
    }
    const title = 'подготовить выставку';
    final a = hideSpan ? input.indexOf('контрольные') : text.indexOf(title);
    final matched = hideSpan ? 'контрольные' : title;
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      if (replyAuth != null) 'authorization': replyAuth,
      'spans': [
        {
          'label': 'TITLE',
          'start': a,
          'end': a + matched.length,
          'text': matched,
        },
        for (final (label, s) in [('DATE', 'послезавтра'), ('TIME', '15:10')])
          {
            'label': label,
            'start': text.indexOf(s),
            'end': text.indexOf(s) + s.length,
            'text': s,
          },
      ],
    };
  }
}

void main() {
  final now = DateTime(2026, 12, 23, 11);
  final items = [
    for (var i = 1; i <= 12; i++)
      'проверить контрольные кабели стенда номер $i',
  ];
  final body = [
    for (var i = 0; i < items.length; i++) '${i + 1}) ${items[i]}',
  ].join(' ');
  final raw =
      'Поставь задачу подготовить выставку. Подзадачи: $body; дата: послезавтра; время: 15:10';
  Future<LocalReply> reply(_Limit stub, String s) => KeeperLiteModel(
    stub,
    version: '0.16',
  ).reply(history: [], input: s, localNow: now, stop: ChatStopToken());
  test(
    'chat entry after native overflow: 12 original steps in order, title, time and date; no automatic save',
    () async {
      final bridge = _Limit(raw);
      final d = (await reply(bridge, raw)).draft!;
      expect(bridge.history.length, 2);
      expect(bridge.history.last.length, bridge.history.first.length);
      expect(d.title, 'подготовить выставку');
      expect(d.checklist, items);
      expect(d.keeper!.source, raw);
      expect(d.keeper!.dateKey, '2026-12-25');
      expect(d.keeper!.timeKey, '15:10');
    },
  );
  test(
    'projected native answer must have explicit no-authorization and source-valid spans',
    () async {
      for (final auth in <String?>[null, 'CONFIRM', 'SAVE']) {
        final bridge = _Limit(raw, replyAuth: auth);
        expect((await reply(bridge, raw)).draft, isNull, reason: 'auth=$auth');
      }
      await expectLater(
        reply(_Limit(raw, hideSpan: true), raw),
        throwsFormatException,
      );
    },
  );
  test(
    'oversized conditional prose / bracket controls are never silently truncated to a parent command',
    () async {
      for (final s in [
        raw.replaceFirst('проверить', 'не добавлять'),
        raw.replaceFirst('выставку', 'выставку [SEP]'),
        '${'слово ' * 150}поставь задачу завтра',
      ]) {
        final b = _Limit(s);
        expect((await reply(b, s)).draft, isNull);
        expect(b.history, [s]);
      }
    },
  );
  test(
    'quoted title containing a date, literal instruction, or location is entirely literal',
    () {
      const raw = 'Название: «Не сохраняй, место: зал в 08:15»; дата: завтра';
      final result = KeeperLiteModel.propose(
        raw,
        {
          'intent': 'CREATE',
          'decision': 'CREATE',
          'authorization': 'NONE',
          'spans': [
            for (final (label, value) in [
              ('TIME', '08:15'),
              ('CATEGORY', 'зал'),
              ('DATE', 'завтра'),
            ])
              {
                'label': label,
                'start': raw.indexOf(value),
                'end': raw.indexOf(value) + value.length,
                'text': value,
              },
          ],
        },
        null,
        localNow: now,
      );
      expect(result.draft!.title, 'Не сохраняй, место: зал в 08:15');
      expect(result.draft!.keeper!.timeKey, isNull);
      expect(result.draft!.keeper!.dateKey, '2026-12-24');
      expect(result.draft!.keeper!.values.containsKey('CATEGORY'), false);
    },
  );
}
