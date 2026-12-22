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

final appRouter = GoRouter(
  initialLocation: '/tasks',
  redirect: (context, state) {
    final uri = state.uri;
    if (uri.scheme != 'qdone') {
      return null;
    }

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
        builder: (_, ref, _) => QDoneShell(
          navigationShell: navigationShell,
          dockStyle: ref.watch(
            settingsControllerProvider.select(
              (s) => s.valueOrNull?.dockStyle ?? DockStyle.liquid,
            ),
          ),
        ),
      ),
      branches: <StatefulShellBranch>[
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: '/calendar',
              builder: (context, state) => const CalendarPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: '/tasks',
              builder: (context, state) => const TasksPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: '/menu',
              builder: (context, state) => const MenuPage(),
              routes: [
                GoRoute(
                  path: 'assistant',
                  builder: (_, _) => const LocalAssistantPage(),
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
