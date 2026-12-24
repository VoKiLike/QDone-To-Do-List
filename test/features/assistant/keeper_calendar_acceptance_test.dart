import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';

void main() {
  test(
    'civil week crosses year and leap days without inventing a past date',
    () {
      for (final (anchor, raw, expected) in [
        (
          DateTime(2026, 12, 31, 23, 58),
          'на этой неделе в воскресенье',
          '2027-01-03',
        ),
        (
          DateTime(2026, 12, 31, 23, 58),
          'на следующей неделе в пятницу',
          '2027-01-08',
        ),
        (DateTime(2026, 12, 31), 'на этой неделе во вторник', null),
        (DateTime(2028, 2, 28, 23, 58), 'завтра', '2028-02-29'),
        (DateTime(2100, 2, 28), '29.02.2100', null),
        (DateTime(2027, 10, 30, 23, 58), 'послезавтра', '2027-11-01'),
        (DateTime(2026, 12, 31), 'после праздников', null),
      ]) {
        final result = KeeperCalendar.date(raw, anchor: anchor);
        expect(
          result == null ? null : KeeperCalendar.dayKey(result),
          expected,
          reason: '$anchor: $raw',
        );
      }
      for (final raw in ['24:00', '11:60', '-1:05', '17:00 или 18:00']) {
        expect(KeeperCalendar.time(raw), isNull, reason: raw);
      }
    },
  );

  test('subtask and reminder words are not the parent appointment', () {
    expect(
      KeeperCalendar.phrases(
        'Встреча, напомни завтра в 09:00',
        dateSpan: 'завтра',
        timeSpan: '09:00',
        update: false,
      ),
      (date: null, time: null, attemptedDate: false, attemptedTime: false),
    );
    for (final (raw, date, time) in [
      ('Урок не в пятницу', 'в пятницу', null),
      ('Встреча после 17:00', null, '17:00'),
      ('Встреча между 16:00 и 18:00', null, '16:00'),
      ('Презентация книги «Завтра»', null, null),
    ]) {
      final result = KeeperCalendar.phrases(
        raw,
        dateSpan: date,
        timeSpan: time,
        update: false,
      );
      expect(result.date, isNull, reason: raw);
      expect(result.time, isNull, reason: raw);
    }
    final result = KeeperCalendar.phrases(
      'Совещание, место офис, дата послезавтра, время 16:00, подзадача позвонить в 09:00',
      dateSpan: 'послезавтра',
      timeSpan: '16:00',
      update: false,
    );
    expect(result.date, 'послезавтра');
    expect(
      KeeperCalendar.clockKey(KeeperCalendar.time(result.time!)!),
      '16:00',
    );
  });
}
