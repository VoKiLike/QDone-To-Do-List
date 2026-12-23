import 'package:qdone/features/onboarding/presentation/qdone_tour.dart';
import 'dart:async';
import 'package:go_router/go_router.dart';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/day_rollover.dart';
import 'package:qdone/core/widgets/palette_ripple.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/core/widgets/qdone_system_bars.dart';
import 'package:qdone/core/constants/app_constants.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/home_widget/data/home_widget_sync_service.dart';
import 'package:qdone/features/home_widget/data/widget_commit_signal.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/startup/presentation/qdone_startup_gate.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_completion_banner.dart';

class QDoneApp extends ConsumerStatefulWidget {
  const QDoneApp({super.key, this.router});

  final GoRouter? router;

  @override
  ConsumerState<QDoneApp> createState() => _QDoneAppState();
}

class _QDoneAppState extends ConsumerState<QDoneApp>
    with WidgetsBindingObserver {
  DateTime? _lastExternalReloadAt;
  Timer? _midnightRefresh;
  final _widgetCheckpoint = WidgetSyncCheckpoint();
  WidgetCommitSignal? _widgetCommits;
  bool _externalWidgetChange = false;
  bool _readingWidgetCommit = false;
  bool _homeWidgetSyncQueued = false;
  bool _startupReleased = false;
  bool _checkedForegroundAccess = false;
  bool _homeWidgetSyncPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _widgetCommits = WidgetCommitSignal()
        ..listen(() {
          _externalWidgetChange = true;
          _widgetCheckpoint.invalidate();
          if (WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed) {
            unawaited(_consumeWidgetCommit());
          }
        });
    }
    _scheduleMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        ref
            .read(settingsControllerProvider.notifier)
            .recoverLostStartupBackground()
            .catchError((_) {}),
      );
    });
  }

  @override
  void dispose() {
    _midnightRefresh?.cancel();
    _widgetCommits?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleMidnight();
      _checkForegroundNotificationAccess();
      unawaited(
        _externalWidgetChange ? _consumeWidgetCommit() : _reloadExternalState(),
      );
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _midnightRefresh?.cancel();
    }
  }

  void _scheduleMidnight() {
    _midnightRefresh?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnightRefresh = Timer(tomorrow.difference(now), () {
      if (!mounted) return;
      unawaited(_reloadExternalState());
      _scheduleMidnight();
    });
  }

  @override
  Widget build(BuildContext context) {
    final (interfaceStyle, background) = ref.watch(
      settingsControllerProvider.select(
        (s) => (
          s.valueOrNull?.interfaceStyle ?? InterfaceStyle.modern,
          s.valueOrNull?.ambientBackgroundStyle ?? AmbientBackgroundStyle.grid,
        ),
      ),
    );
    final mode = ref.watch(
      settingsControllerProvider.select(
        (s) => s.valueOrNull?.themeMode ?? AppThemeMode.dark,
      ),
    );
    ref.listen(
      settingsControllerProvider.select((s) {
        final v = s.valueOrNull;
        return (
          v?.themeMode,
          v?.widgetColorStyle,
          v?.widgetTaskLimit,
          v?.widgetShowsCompleted,
          v?.widgetShowsOverdue,
          v?.compactWidget,
          v?.widgetTransparency,
        );
      }),
      (_, _) => _syncHomeWidget(ref),
    );
    // A native/slow preferences load can outlast the splash watchdog. Retry
    // when the user's preference becomes known rather than waiting for re-entry.
    ref.listen(
      settingsControllerProvider.select(
        (s) => s.valueOrNull?.notificationsEnabled,
      ),
      (_, enabled) {
        if (enabled == true && _startupReleased && !_checkedForegroundAccess) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _checkForegroundNotificationAccess();
          });
        }
      },
    );
    ref.listen(tasksControllerProvider, (_, _) => _syncHomeWidget(ref));
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(interfaceStyle, background),
      darkTheme: switch (mode) {
        AppThemeMode.indigo => AppTheme.indigo(interfaceStyle, background),
        AppThemeMode.turquoise => AppTheme.turquoise(
          interfaceStyle,
          background,
        ),
        _ => AppTheme.dark(interfaceStyle, background),
      },
      themeMode: ref.watch(effectiveThemeModeProvider),
      // A single painted ripple handles palette changes without interpolating
      // hundreds of ThemeExtensions and layout widgets on every frame.
      themeAnimationDuration: Duration.zero,
      locale: const Locale('ru'),
      supportedLocales: QDoneLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        QDoneLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      routerConfig: widget.router ?? appRouter,
      builder: (context, child) {
        return QDoneSystemBars(
          child: PaletteRipple(
            child: QDoneStartupGate(
              onReleased: _handleStartupReleased,
              child: TaskCompletionBannerHost(
                child: QDoneTourHost(
                  router: widget.router ?? appRouter,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleStartupReleased() {
    if (_startupReleased) {
      return;
    }
    _startupReleased = true;
    _checkForegroundNotificationAccess();
    ref.read(tasksControllerProvider.notifier).scheduleNotificationRefresh();
    if (_homeWidgetSyncPending) {
      _homeWidgetSyncPending = false;
      _syncHomeWidget(ref);
    }
  }

  // The actual, visible app owns the install prompt, not the optional tour,
  // worker, widget callback or an automatic trip to Android settings.
  void _checkForegroundNotificationAccess() {
    if (_checkedForegroundAccess ||
        !_startupReleased ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ref
                .read(settingsControllerProvider)
                .valueOrNull
                ?.notificationsEnabled !=
            true) {
      return;
    }
    _checkedForegroundAccess = true;
    final gate = ref.read(reminderPermissionGateProvider);
    unawaited(
      gate.check().then((access) {
        if (mounted && access.status == ReminderAccessStatus.ready) {
          ref
              .read(tasksControllerProvider.notifier)
              .scheduleNotificationRefresh();
        }
      }),
    );
  }

  Future<void> _consumeWidgetCommit() async {
    if (_readingWidgetCommit || !mounted) return;
    _readingWidgetCommit = true;
    try {
      while (mounted && _externalWidgetChange) {
        _externalWidgetChange = false;
        // The background callback already owns the post-commit alarm repair.
        await ref
            .read(tasksControllerProvider.notifier)
            .reloadExternal(reconcileAlarms: false);
      }
    } finally {
      _readingWidgetCommit = false;
    }
  }

  Future<void> _reloadExternalState() async {
    final now = DateTime.now();
    if (!shouldReloadExternalState(_lastExternalReloadAt, now)) {
      return;
    }
    _lastExternalReloadAt = now;
    await ref.read(settingsControllerProvider.notifier).reloadExternal();
    await ref.read(tasksControllerProvider.notifier).reloadExternal();
  }

  void _syncHomeWidget(WidgetRef ref) {
    if (!_startupReleased) {
      _homeWidgetSyncPending = true;
      return;
    }
    if (_homeWidgetSyncQueued) {
      _homeWidgetSyncPending = true;
      return;
    }
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null) {
      return;
    }
    _homeWidgetSyncQueued = true;
    _trace('home widget sync');
    unawaited(_performHomeWidgetSync(ref, settings));
  }

  Future<void> _performHomeWidgetSync(
    WidgetRef ref,
    UserSettings settings,
  ) async {
    try {
      final asOf = DateTime.now();
      final service = ref.read(homeWidgetSyncServiceProvider);
      final snapshot = await service.buildRollingSnapshot(
        taskRepository: ref.read(taskRepositoryProvider),
        settings: settings,
        asOf: asOf,
      );
      if (!mounted) return;
      await _widgetCheckpoint.publishIfChanged(
        snapshot,
        service.publishSnapshot,
      );
    } catch (_) {
      // Home-screen widgets are not available on every supported platform.
    } finally {
      _homeWidgetSyncQueued = false;
      if (mounted && _homeWidgetSyncPending) {
        _homeWidgetSyncPending = false;
        _syncHomeWidget(ref);
      }
    }
  }
}

void _trace(String name) {
  if (kDebugMode || kProfileMode) {
    developer.Timeline.instantSync('qdone.$name');
  }
}
