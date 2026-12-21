import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_achievement_overlay.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_pulse_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_section.dart';
import 'package:qdone/shared/components/qdone_scroll_coordinator.dart';

class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key});

  @override
  ConsumerState<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends ConsumerState<TasksPage> {
  final ScrollController _scrollController = ScrollController();
  DateTime? _observedDay;
  int? _lastCompleted;
  int _lastExtraCompleted = 0;

  @override
  void initState() {
    super.initState();
    QDoneScrollCoordinator.instance.attach(1, _scrollController);
  }

  @override
  void dispose() {
    QDoneScrollCoordinator.instance.detach(1, _scrollController);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tasksState = ref.watch(tasksControllerProvider);
    final strings = QDoneLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: tasksState.when(
        loading: () => const _TasksLoadingState(),
        error: (error, stackTrace) => _ErrorState(
          error: error,
          onRetry: () => ref.read(tasksControllerProvider.notifier).load(),
        ),
        data: (feed) {
          _observeDailyAchievement(feed.dailySummary);
          final controller = ref.read(tasksControllerProvider.notifier);
          return RefreshIndicator(
            onRefresh: controller.load,
            child: CustomScrollView(
              key: const PageStorageKey<String>('tasks-scroll'),
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 140),
                  sliver: SliverMainAxisGroup(
                    slivers: <Widget>[
                      SliverToBoxAdapter(
                        child: _Header(
                          onAdd: () => TaskFormModal.show(context, ref),
                        ),
                      ),
                      _gap(16),
                      SliverToBoxAdapter(
                        child: DailyPulseCard(summary: feed.dailySummary),
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.overdue,
                        feed: feed,
                        title: strings.text('overdue'),
                        icon: Icons.error_outline_rounded,
                        accent: AppColors.warningFor(context),
                        initiallyExpanded: true,
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.current,
                        feed: feed,
                        title: strings.text('current'),
                        icon: Icons.radio_button_checked_rounded,
                        accent: AppColors.primaryFor(context),
                        initiallyExpanded: true,
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.future,
                        feed: feed,
                        title: strings.text('future'),
                        icon: Icons.schedule_rounded,
                        accent: AppColors.secondaryFor(context),
                        initiallyExpanded: false,
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.completed,
                        feed: feed,
                        title: strings.text('completed'),
                        icon: Icons.check_circle_outline_rounded,
                        accent: AppColors.subdued(context),
                        initiallyExpanded: false,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _observeDailyAchievement(TaskDailySummary summary) {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    if (_observedDay != day || _lastCompleted == null) {
      _observedDay = day;
      _lastCompleted = summary.completed;
      _lastExtraCompleted = summary.extraCompleted;
      return;
    }
    final completedIncreased = summary.completed > _lastCompleted!;
    final extraIncreased = summary.extraCompleted > _lastExtraCompleted;
    _lastCompleted = summary.completed;
    _lastExtraCompleted = summary.extraCompleted;
    if (!completedIncreased && !extraIncreased) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      showDailyAchievementOverlay(
        context,
        completed: summary.completed,
        planned: summary.plannedTotal,
        extraCompleted: summary.extraCompleted,
      );
    });
  }

  Widget _section(
    BuildContext context,
    WidgetRef ref, {
    required TaskSectionKind kind,
    required TasksFeedState feed,
    required String title,
    required IconData icon,
    required Color accent,
    required bool initiallyExpanded,
  }) {
    final section = feed.section(kind);
    final controller = ref.read(tasksControllerProvider.notifier);
    final completed = kind == TaskSectionKind.completed;
    return TaskSection(
      key: ValueKey<TaskSectionKind>(kind),
      title: title,
      tasks: section.tasks,
      totalCount: section.totalCount,
      icon: icon,
      accent: accent,
      initiallyExpanded: initiallyExpanded,
      hasMore: section.hasMore,
      isLoadingMore: section.isLoadingMore,
      onLoadMore: () => controller.loadMore(kind),
      onDone: completed ? controller.restore : controller.complete,
      onRestore: controller.restore,
      onArchive: controller.archive,
      onEdit: (task) => TaskFormModal.show(context, ref, task: task),
      onToggleSubtask: controller.toggleSubtask,
    );
  }
}

SliverToBoxAdapter _gap(double height) {
  return SliverToBoxAdapter(child: SizedBox(height: height));
}

class _Header extends StatelessWidget {
  const _Header({this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const Expanded(child: QDoneBrandText(fontSize: 28, letterSpacing: 4.8)),
        NeonActionButton(
          onPressed: onAdd,
          label: const Text('+', style: TextStyle(fontSize: 22, height: 1)),
          height: 48,
          attentionGlow: true,
        ),
      ],
    );
  }
}

class _TasksLoadingState extends StatelessWidget {
  const _TasksLoadingState();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 140),
      children: <Widget>[
        const _Header(),
        const SizedBox(height: 16),
        GlassPanel(
          borderRadius: 30,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 72,
                height: 12,
                decoration: BoxDecoration(
                  color: AppColors.primaryFor(context).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Готовим задачи',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                'Загружаем только ближайшие страницы списка.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.subdued(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.error_outline_rounded,
              color: AppColors.warningFor(context),
              size: 42,
            ),
            const SizedBox(height: 12),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            QDoneMaterialTapFeedback(
              onTap: onRetry,
              semanticLabel: 'Повторить',
              child: FilledButton(
                onPressed: () {},
                child: const Text('Повторить'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
