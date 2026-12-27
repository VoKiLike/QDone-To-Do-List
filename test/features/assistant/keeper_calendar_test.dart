import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';

Map<String, Object> model(
  String text,
  String intent,
  Map<String, String> labels,
) => {
  'intent': intent,
  'decision': intent == 'CREATE' ? 'CREATE' : 'CORRECT',
  'spans': [
    for (final e in labels.entries)
      {
        'label': e.key,
        'text': e.value,
        'start': text.indexOf(e.value),
        'end': text.indexOf(e.value) + e.value.length,
      },
  ],
};
void main() {
  test(
    'Sunday belongs to the anchored local ISO week, not the visible month',
    () {
      for (final (d, expectDay) in [(24, 27), (27, 27), (28, 3)]) {
        final a = DateTime(2026, 12, d, 12);
        final x = KeeperCalendar.date(
          'на этой неделе в воскресенье',
          anchor: a,
        )!;
        expect(x.day, expectDay);
        expect(x.year, d == 28 ? 2027 : 2026);
      }
      expect(
        KeeperCalendar.date(
          'в пятницу этой недели',
          anchor: DateTime(2026, 12, 24),
        ),
        DateTime(2026, 12, 25),
      );
      expect(
        KeeperCalendar.date(
          'в пятницу этой недели',
          anchor: DateTime(2026, 12, 27),
        ),
        isNull,
      );
    },
  );
  test(
    'machine slots plus bounded date recover real user fields; edits persist across midnight',
    () {
      const initial =
          'Поставь задачу встреча, дата 25.12, время 17:00, место библиотека, подзадача взять блокнот';
      final draft = KeeperLiteModel.propose(
        initial,
        model(initial, 'CREATE', {
          'TITLE': 'встреча',
          'DATE': '25.12',
          'TIME': '17:00',
          'SUBTASK': 'взять блокнот',
        }),
        null,
        localNow: DateTime(2026, 12, 24, 23, 59),
      ).draft!;
      expect(draft.notes, 'Место: библиотека');
      expect(draft.checklist, ['взять блокнот']);
      expect(draft.keeper!.dateKey, '2026-12-25');
      expect(draft.keeper!.timeKey, '17:00');
      final restored = KeeperFields.fromJson(draft.keeper!.toJson());
      expect(restored.dateKey, '2026-12-25');
      expect(restored.timeKey, '17:00');
      const edit = 'Ой, не на 17:00, а на 14:00';
      final change = KeeperLiteModel.propose(
        edit,
        model(edit, 'UPDATE', {'OLD_TIME': '17:00', 'TIME': '14:00'}),
        draft,
        localNow: DateTime(2026, 12, 25, 0, 1),
      ).draft!;
      expect(change.keeper!.timeKey, '14:00');
      expect(change.keeper!.dateKey, restored.dateKey);
      const later = 'перенеси на день позже';
      final next = KeeperLiteModel.propose(
        later,
        model(later, 'UPDATE', {}),
        change,
        localNow: DateTime(2026, 12, 25, 0, 2),
      ).draft!;
      expect(next.keeper!.dateKey, '2026-12-26');
      expect(next.keeper!.timeKey, '14:00');
    },
  );
  test(
    'seven host ONNX v0.9 outputs project into editable calendar drafts',
    () {
      final fixture =
          jsonDecode(
                File(
                  'test/fixtures/keeper-lite-v09-calendar-samples.json',
                ).readAsStringSync(),
              )
              as List;
      final at = DateTime(2026, 12, 24, 12);
      final drafts = [
        for (final f in fixture.take(5))
          KeeperLiteModel.propose(
            f['input'] as String,
            Map<String, dynamic>.from(f['result'] as Map),
            null,
            localNow: at,
          ).draft!,
      ];
      expect(drafts.map((d) => d.keeper!.dateKey), [
        '2026-12-26',
        '2026-12-27',
        '2026-12-25',
        '2026-12-25',
        '2026-12-25',
      ]);
      final company = drafts[3];
      expect(company.title, 'встреча');
      expect(company.notes, 'Место: библиотека');
      expect(company.keeper!.values.containsKey('CATEGORY'), false);
      expect(company.checklist, ['взять блокнот', 'проверить расписание']);
      expect(company.keeper!.timeKey, '17:00');
      expect(drafts.last.title, 'купить молоко');
      final corrected = [
        for (final f in fixture.skip(5))
          KeeperLiteModel.propose(
            f['input'] as String,
            Map<String, dynamic>.from(f['result'] as Map),
            company,
            localNow: at,
          ).draft!,
      ];
      expect(corrected.first.keeper!.dateKey, '2026-12-26');
      expect(corrected.last.keeper!.timeKey, '14:00');
    },
  );
  test('an unresolved week edit retains but locks the previous snapshot', () {
    const initial = 'Встреча завтра в 17:00';
    final draft = KeeperLiteModel.propose(
      initial,
      model(initial, 'CREATE', {
        'TITLE': 'Встреча',
        'DATE': 'завтра',
        'TIME': '17:00',
      }),
      null,
      localNow: DateTime(2026, 12, 24),
    ).draft!;
    const moved = 'перенеси на следующей неделе';
    final r = KeeperLiteModel.propose(
      moved,
      model(moved, 'UPDATE', {'DATE': 'на следующей неделе'}),
      draft,
      localNow: DateTime(2026, 12, 24),
    ).draft!;
    expect(r.keeper!.locked, isTrue);
    expect(r.keeper!.dateKey, draft.keeper!.dateKey);
    expect(r.keeper!.values, draft.keeper!.values);
    expect(r.keeper!.timeKey, '17:00');
  });
  test('missing fields are not fabricated; calendar days survive DST', () {
    expect(KeeperCalendar.date('31.02', anchor: DateTime(2026, 1, 1)), isNull);
    expect(
      KeeperCalendar.date('завтра', anchor: DateTime(2027, 3, 28, 0, 2)),
      DateTime(2027, 3, 29),
    );
    expect(KeeperFields(source: 'x', values: {}).resolvedTime, isNull);
    final gap = KeeperFields(
      source: 'x',
      values: {},
      dateKey: '2027-03-28',
      timeKey: '02:30',
    );
    expect(
      gap.resolvedTime?.hour,
      DateTime(2027, 3, 28, 2, 30).hour == 2 ? 2 : null,
    );
  });
}
