import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/keeper_release_catalog.dart';
import 'package:qdone/features/assistant/presentation/keeper_settings_page.dart';
import 'package:qdone/features/assistant/presentation/keeper_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/painted_transition.dart';

void main() {
  testWidgets(
    'menu goes to installer, explicit import refreshes; no cloud opens on entry',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var installed = false, imports = 0, opens = 0;
      var invalidImport = false;
      var downloads = 0;
      var mode = 'private';
      var cancelCalls = 0;
      String? lastUrl;
      final stalled = Completer<bool>();
      var selectedVersion = '0.11';
      messenger.setMockMethodCallHandler(KeeperBridge.channel, (c) async {
        switch (c.method) {
          case 'status':
            return installed ? 'ready:$selectedVersion' : 'absent';
          case 'import':
            imports++;
            if (invalidImport) throw PlatformException(code: 'verification');
            installed = true;
            return true;
          case 'hubInstall':
            downloads++;
            lastUrl = (c.arguments as Map?)?['url'] as String?;
            if (mode == 'private') throw PlatformException(code: 'private');
            if (mode == 'stall') return stalled.future;
            return true;
          case 'hubProgress':
            return {
              'phase': 'loading',
              'received': 4000000,
              'expected': 16000000,
            };
          case 'hubCancel':
            cancelCalls++;
            if (!stalled.isCompleted) {
              stalled.completeError(PlatformException(code: 'cancelled'));
            }
            return true;
          case 'release':
            return null;
        }
        throw UnimplementedError(c.method);
      });
      messenger.setMockMethodCallHandler(KeeperReleaseCatalog.channel, (
        c,
      ) async {
        if (c.method == 'keeperSources') {
          return {'huggingface': 'https://huggingface.co/QBiXTeam/keeper-lite'};
        }
        if (c.method == 'openKeeperSource') {
          expect(c.arguments, 'huggingface');
          opens++;
          return false;
        }
        return false;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(KeeperBridge.channel, null);
        messenger.setMockMethodCallHandler(KeeperReleaseCatalog.channel, null);
      });
      final router = createAppRouter();
      router.go('/menu');
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpRouteFrames();
      await tester.tap(find.text('Локальный помощник'));
      await tester.pumpRouteFrames();
      expect(find.byType(KeeperSettingsPage), findsOneWidget);
      expect(find.text('Установить из файла'), findsOneWidget);
      expect(imports, 0);
      expect(downloads, 0);
      expect(find.text('Установить с Hugging Face'), findsOneWidget);
      expect(opens, 0);
      final install = find.byKey(const ValueKey('keeper-local-install'));
      await tester.tap(install);
      await tester.pumpRouteFrames();
      expect(imports, 1);
      expect(find.text('Кипер Lite установлен и проверен.'), findsOneWidget);
      expect(find.text('Заменить из файла'), findsOneWidget);
      expect(find.textContaining('Установлен · версия 0.11'), findsOneWidget);
      selectedVersion = '1.23.4';
      await tester.tap(find.byKey(const ValueKey('keeper-local-install')));
      await tester.pumpRouteFrames();
      expect(imports, 2);
      expect(find.textContaining('Установлен · версия 1.23.4'), findsOneWidget);
      selectedVersion = '0.9';
      await tester.tap(find.byKey(const ValueKey('keeper-local-install')));
      await tester.pumpRouteFrames();
      expect(imports, 3);
      expect(find.textContaining('Установлен · версия 0.9'), findsOneWidget);
      expect(opens, 0);
      invalidImport = true;
      await tester.tap(find.byKey(const ValueKey('keeper-local-install')));
      await tester.pumpRouteFrames();
      expect(imports, 4);
      expect(find.textContaining('Установлен · версия 0.9'), findsOneWidget);
      expect(
        find.textContaining('Не удалось проверить файл .qkeeper'),
        findsOneWidget,
      );
      final source = find.byKey(const ValueKey('keeper-source-huggingface'));
      await tester.ensureVisible(source);
      await tester.tap(source);
      await tester.pumpRouteFrames();
      expect(opens, 0);
      expect(imports, 4);
      expect(downloads, 1);
      expect(lastUrl, isNull);
      expect(find.textContaining('Нет публичного доступа'), findsOneWidget);
      expect(find.textContaining('Установлен · версия 0.9'), findsOneWidget);
      final custom = find.byKey(const ValueKey('keeper-custom-url'));
      await tester.ensureVisible(custom);
      await tester.tap(custom);
      await tester.pumpRouteFrames();
      const url =
          'https://huggingface.co/example/models/blob/main/other.qkeeper';
      await tester.enterText(find.byType(TextField), url);
      mode = 'ok';
      await tester.tap(find.widgetWithText(TextButton, 'Установить'));
      await tester.pumpRouteFrames();
      expect(downloads, 2);
      expect(lastUrl, url);
      expect(find.text('Кипер Lite установлен и проверен.'), findsOneWidget);
      mode = 'stall';
      final list = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      list.position.jumpTo(list.position.minScrollExtent);
      await tester.pumpRouteFrames();
      await tester.tap(source);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final cancel = find.text('Отменить загрузку');
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpRouteFrames();
      expect(cancelCalls, 1);
      expect(find.text('Загрузка отменена.'), findsOneWidget);
      expect(opens, 0);
      final history = find.text('История диалогов');
      await tester.ensureVisible(history);
      await tester.tap(history);
      await tester.pumpRouteFrames();
      await tester.pumpRouteFrames();
      expect(find.textContaining('Отправьте первую запись'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('high-contrast sheet is solid, readable without blur', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(highContrast: true),
          child: child!,
        ),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              child: const Text('Открыть'),
              onPressed: () => showKeeperSheet<void>(
                context: ctx,
                builder: (_) => const Text('Содержимое'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    expect(find.text('Содержимое'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      tester
          .widget<Material>(find.byKey(const ValueKey('keeper-sheet-surface')))
          .color
          ?.a,
      1.0,
    );
  });
}
