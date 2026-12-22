import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (name, path) in [
      ('QDoneBrand', 'assets/fonts/Orbitron-VariableFont_wght.ttf'),
      ('QDoneText', 'assets/fonts/Onest-400.ttf'),
      ('QDoneText', 'assets/fonts/Onest-600.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(path))).load();
    }
  });
  testWidgets(
    'assistant route to real task form: cancel writes nothing; confirm creates one reviewed row',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await tester.runAsync(repo.initialize);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final capture = GlobalKey();
      appRouter.go('/menu/assistant');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(
            key: capture,
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.indigo(),
              routerConfig: appRouter,
              locale: const Locale('ru'),
              supportedLocales: QDoneLocalizations.supportedLocales,
              localizationsDelegates: const [
                QDoneLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
            ),
          ),
        ),
      );
      await tester.pumpRouteFrames();
      await _capture(tester, capture, 'QDone-assistant-empty');
      await _tap(tester, find.text('Подготовить урок'));
      await _tap(tester, find.byKey(const ValueKey('assistant-send')));
      final review = find.byKey(const ValueKey('assistant-review'));
      await tester.ensureVisible(find.text('Локальный помощник'));
      await tester.pumpRouteFrames();
      await _capture(tester, capture, 'QDone-assistant');
      await _tap(tester, review);
      expect(find.byType(TaskFormSheet), findsOneWidget);
      expect(await repo.readAll(), isEmpty);
      await _tap(tester, find.byTooltip('Закрыть'));
      expect(await repo.readAll(), isEmpty);
      await _tap(tester, review);
      final title = find.widgetWithText(TextField, 'подготовить урок');
      await tester.enterText(title, 'Провести занятие');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpRouteFrames();
      final save = find.text('Создать задачу');
      await tester.scrollUntilVisible(
        save,
        350,
        scrollable: find.byType(Scrollable).last,
      );
      await _tap(tester, save);
      final tasks = await repo.readAll();
      expect(tasks.single.title, 'Провести занятие');
      expect(tasks.single.subtasks.map((s) => s.title), [
        'Выбрать тему',
        'Собрать материалы',
      ]);
      expect(tasks.single.dueTime, const TimeOfDay(hour: 9, minute: 30));
      expect(find.text('Добавлено в план'), findsOneWidget);
      expect(review, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpRouteFrames();
  await tester.tap(f);
  await tester.pumpRouteFrames();
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['QDONE_ASSISTANT_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.pumpRouteFrames();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      img.dispose();
    }
  });
}
