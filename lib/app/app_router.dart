import 'package:qdone/features/assistant/presentation/keeper_settings_page.dart';
import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/calendar/presentation/pages/calendar_page.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';
import 'package:qdone/features/tasks/presentation/pages/task_detail_page.dart';
import 'package:qdone/features/tasks/presentation/pages/tasks_page.dart';
import 'package:qdone/shared/components/qdone_shell.dart';
import 'package:qdone/shared/components/qdone_destinations.dart';

/// The normal destination is fixed once per cold launch. GoRouter lets a
/// non-root platform route override initialLocation; changing the preference
/// in Settings never redirects an existing navigation stack.
final appRouter = createAppRouter();

GoRouter createAppRouter([StartupPage start = StartupPage.tasks]) => GoRouter(
  initialLocation: switch (start) {
    StartupPage.tasks => QDoneDestination.tasks.location,
    StartupPage.calendar => QDoneDestination.calendar.location,
    StartupPage.assistant => QDoneDestination.assistant.location,
  },
  redirect: (context, state) {
    final uri = state.uri;
    if (uri.scheme != 'qdone') {
      return null;
    }
    if (uri.host == 'assistant') return '/assistant';

    if (uri.host == 'home') {
      return '/tasks';
    }
    if (uri.host == 'widget') return '/menu/widget';
    if (uri.host == 'menu') {
      return '/menu';
    }
    if ((uri.host == 'task' || uri.host == 'focus') &&
        uri.pathSegments.isNotEmpty) {
      return '/focus/${Uri.encodeComponent(uri.pathSegments.first)}';
    }
    return '/tasks';
  },
  routes: <RouteBase>[
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => Consumer(
        builder: (_, ref, _) => TourBackScope(
          child: QDoneShell(
            navigationShell: navigationShell,
            onNewChat: () =>
                ref.read(assistantNewChatSignalProvider.notifier).state++,
            dockStyle: ref.watch(
              settingsControllerProvider.select(
                (s) => s.valueOrNull?.dockStyle ?? DockStyle.liquid,
              ),
            ),
          ),
        ),
      ),
      branches: <StatefulShellBranch>[
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: QDoneDestination.calendar.location,
              builder: (context, state) => const CalendarPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: QDoneDestination.tasks.location,
              builder: (context, state) => const TasksPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: QDoneDestination.assistant.location,
              builder: (_, _) => const LocalAssistantPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: QDoneDestination.menu.location,
              builder: (context, state) => const MenuPage(),
              routes: [
                GoRoute(
                  path: 'keeper-settings',
                  builder: (_, _) => const KeeperSettingsPage(),
                ),
                // Old Preview deep links land on the same chat destination.
                GoRoute(
                  path: 'assistant',
                  redirect: (_, _) => QDoneDestination.assistant.location,
                ),
                GoRoute(
                  path: 'reminders',
                  builder: (_, _) => const ReminderPreferencesPage(),
                ),
                GoRoute(
                  path: 'widget',
                  builder: (_, _) => const AndroidWidgetPreferencesPage(),
                ),
                GoRoute(
                  path: 'customization',
                  builder: (_, _) => const CustomizationPage(),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(path: '/tour', redirect: (_, _) => '/tasks'),
    GoRoute(
      path: '/focus/:taskId',
      pageBuilder: (context, state) {
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        return CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          reverseTransitionDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          child: TaskDetailPage(taskId: state.pathParameters['taskId']!),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              reduceMotion
              ? child
              : FadeTransition(opacity: animation, child: child),
        );
      },
    ),
  ],
);
