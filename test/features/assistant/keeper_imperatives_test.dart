import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_ru_imperatives.dart';
import 'package:qdone/features/assistant/domain/keeper_colloquial_cue.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bundled, offline exact wordform membership; no suffix guessing',
    () async {
      for (final x in ['отнеси', 'положи', 'заполни']) {
        expect(await KeeperRuImperatives.contains(x), isTrue, reason: x);
      }
      for (final x in [
        'книжечка',
        '0123',
        'несуществотнеси',
        'полож',
        'мой',
        'удали',
      ]) {
        expect(await KeeperRuImperatives.contains(x), isFalse, reason: x);
      }
      for (final n in [0, 4, 19, 40]) {
        expect(KeeperRuImperatives.lookup(ByteData(n), 'положи'), isFalse);
      }
    },
  );
  const first = {
    'intent': 'OTHER',
    'decision': 'OTHER',
    'authorization': 'NONE',
    'spans': [],
  };
  final now = DateTime(2026, 12, 31);
  Future<(bool, int)> run(
    String body,
    String title, {
    String intent = 'CREATE',
    String auth = 'NONE',
    bool exists = true,
  }) async {
    final cue = KeeperColloquialCue.prepare('закинь таску $body', first);
    if (cue == null) return (false, 0);
    final text = cue.projected, start = text.indexOf(title);
    final result = {
      'intent': intent,
      'decision': 'CREATE',
      'authorization': auth,
      'spans': [
        {
          'label': 'TITLE',
          'text': title,
          'start': start,
          'end': start + title.length,
        },
      ],
    };
    var calls = 0;
    final r = await cue.acceptWithMorphology(result, now, (word) async {
      calls++;
      return exists;
    });
    return (r != null, calls);
  }

  test(
    'only an otherwise fully-source-grounded imperative reaches dictionary',
    () async {
      expect(await run('отнеси тетради', 'отнеси тетради'), (true, 1));
      expect(await run('отнеси тетради', 'отнеси тетради', exists: false), (
        false,
        1,
      ));
      expect(await run('отнести тетради', 'отнести тетради'), (true, 0));
      for (final p in [
        ('отнеси тетради', 'тетради'),
        ('отнеси тетради в мае', 'отнеси тетради'),
        ('положи конверт или чек', 'положи конверт'),
        ('если отнеси тетради', 'отнеси тетради'),
        ('покажи старую задачу', 'покажи старую задачу'),
        ('положи конверт и забери чек', 'положи конверт и забери чек'),
        ('«положи конверт»', 'положи конверт'),
        ('не положи конверт', 'положи конверт'),
        ('отнеси', 'отнеси'),
      ]) {
        expect(await run(p.$1, p.$2), (false, 0), reason: p.$1);
      }
      expect(await run('отнеси тетради', 'отнеси тетради', intent: 'UPDATE'), (
        false,
        0,
      ));
      expect(await run('отнеси тетради', 'отнеси тетради', auth: 'CONFIRM'), (
        false,
        0,
      ));
    },
  );
}
