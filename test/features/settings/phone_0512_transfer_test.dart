import 'dart:convert';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

Map<String, dynamic> phone() =>
    jsonDecode(r'''{
 "app":"QDone","schemaVersion":3,
 "settings":{"themeMode":"indigo","calendarShowCompleted":false,"defaultCategoryId":"lab","startupUseCustomBackground":true,"selectedStartupBackgroundPath":"/other-install/photo"},
 "tasks":[{"id":"a","title":"Проверить стенд","description":"Два этапа","status":"active","isArchived":false,"dueTime":"17:5","createdAt":"2026-02-02T07:00:00.000","dueDate":"2026-02-04T00:00:00.000","category":{"id":"lab","name":"Лаборатория","colorValue":123456},"priority":"high","energyLevel":"low",
 "recurrenceRule":{"type":"weekly","interval":1,"intervalUnit":"weeks","selectedWeekdays":[2,4],"timesOfDay":["17:5"],"isEnabled":true},
 "reminders":[{"taskId":"a","id":"r1","isEnabled":true,"dateTime":"2026-02-04T17:00:00.000"},{"taskId":"a","id":"r2","isEnabled":false,"dateTime":"2026-02-04T16:30:00.000"}],
 "subtasks":[{"id":"s1","title":"Включить","isCompleted":true,"completedAt":"2026-02-03T11:22:33.000"},{"id":"s2","title":"Измерить","isCompleted":false,"completedAt":null}]},
 {"id":"b","title":"Архив","status":"archived","isArchived":true,"dueTime":"9:0","dueDate":"2026-01-01","createdAt":"2026-01-01","subtasks":[]}]
}''')
        as Map<String, dynamic>;

void main() {
  test('0.5.12 v3 export -> Preview SQLite -> portable v4', () async {
    final db = QDoneDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final raw = phone();
    final p = QDoneBackup.decode(jsonEncode(raw));
    final settings = p.settingsFor(
      const UserSettings(defaultReminderMinutes: 45),
    );
    expect(settings.startupUseCustomBackground, false);
    expect(settings.defaultReminderMinutes, 45);
    expect(settings.defaultCategoryId, 'lab');
    expect(settings.calendarShowCompleted, false);
    await db.replaceTasks(p.tasks, completions: p.completions);
    final saved = await db.allTasks();
    final a = saved.firstWhere((e) => e.id == 'a');
    expect(a.subtasks.map((s) => s.id), ['s1', 's2']);
    expect(a.subtasks.first.done, true);
    expect(a.subtasks.first.completedAt, DateTime(2026, 2, 3, 11, 22, 33));
    expect(a.reminders.last.isEnabled, false);
    expect(a.recurrenceRule.selectedWeekdays, [2, 4]);
    expect(saved.firstWhere((t) => t.id == 'b').isArchived, true);
    expect(a.category.name, 'Лаборатория');
    final out = QDoneBackup.encode(tasks: saved, settings: settings);
    expect(jsonDecode(out)['schemaVersion'], 4);
    final back = QDoneBackup.decode(out);
    expect(back.tasks.map((t) => t.toJson()), saved.map((t) => t.toJson()));
  });
  test(
    'malformed dates, foreign backups and conflicting flags fail before writes',
    () {
      for (final mutate in <void Function(Map<String, dynamic>)>[
        (m) => m['tasks'][0]['subtasks'][0]['done'] = false,
        (m) => m['tasks'][0]['dueTime'] = '25:11',
        (m) => m['tasks'][0]['reminders'][0]['taskId'] = 'b',
        (m) => m['schemaVersion'] = 3.5,
        (m) => m['app'] = 'Foreign',
      ]) {
        final m = phone();
        mutate(m);
        expect(() => QDoneBackup.decode(jsonEncode(m)), throwsFormatException);
      }
    },
  );
}
