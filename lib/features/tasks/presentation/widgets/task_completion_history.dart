import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/tasks/domain/services/task_completion_trend.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

final _completionTrendProvider = FutureProvider.autoDispose
    .family<TaskCompletionTrend, ({String id, CompletionCadence cadence})>((
      ref,
      request,
    ) {
      ref.watch(tasksControllerProvider);
      return TaskCompletionTrend.load(
        repository: ref.watch(taskRepositoryProvider),
        taskId: request.id,
        cadence: request.cadence,
        now: DateTime.now(),
      );
    });

class TaskCompletionHistory extends ConsumerWidget {
  const TaskCompletionHistory({
    super.key,
    required this.taskId,
    required this.cadence,
  });

  final String taskId;
  final CompletionCadence cadence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _completionTrendProvider((id: taskId, cadence: cadence));
    final state = ref.watch(provider);
    final tokens = AppColors.tokens(context);
    final text = Theme.of(context).textTheme;
    final trend = state.valueOrNull;
    final total = state.hasError ? 0 : (trend?.total ?? 0);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.bar_chart_rounded,
                  color: tokens.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'История выполнения',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (total > 0) ...[
                const SizedBox(width: 8),
                Semantics(
                  label: 'Всего отметок за период: $total',
                  excludeSemantics: true,
                  child: DecoratedBox(
                    decoration: QDoneShape.surface(
                      context,
                      BoxDecoration(
                        color: tokens.primary.withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      radius: 8,
                      cut: 9,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      child: Text(
                        '$total',
                        key: const ValueKey('task-history-count'),
                        style: text.labelLarge?.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          if (state.hasError) ...[
            Text(
              'Не удалось загрузить историю.',
              style: text.bodySmall?.copyWith(color: tokens.subdued),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('Загрузить снова'),
              ),
            ),
          ] else if (trend == null)
            Text(
              'Загрузка отметок…',
              style: text.bodySmall?.copyWith(color: tokens.subdued),
            )
          else if (total == 0)
            Text(
              '${cadence.caption}: пока без сохранённых отметок.',
              key: const ValueKey('task-history-empty'),
              style: text.bodySmall?.copyWith(
                color: tokens.subdued,
                height: 1.4,
              ),
            )
          else ...[
            Text(
              '${cadence.caption} · по датам отметок',
              style: text.bodySmall?.copyWith(
                color: tokens.subdued,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            _PeriodChart(trend: trend),
          ],
        ],
      ),
    );
  }
}

class _PeriodChart extends StatelessWidget {
  const _PeriodChart({required this.trend});

  final TaskCompletionTrend trend;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    final peak = trend.periods.map((point) => point.count).reduce(math.max);
    final dateStyle = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: tokens.subdued);
    final countStyle = dateStyle?.copyWith(
      color: tokens.foreground,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    String label(DateTime date) => switch (trend.cadence) {
      CompletionCadence.day ||
      CompletionCadence.week => DateFormat('dd.MM').format(date),
      CompletionCadence.month => const [
        'янв',
        'фев',
        'мар',
        'апр',
        'май',
        'июн',
        'июл',
        'авг',
        'сен',
        'окт',
        'ноя',
        'дек',
      ][date.month - 1],
      CompletionCadence.year => '${date.year}',
    };
    String readable(CompletionPeriod p) {
      final fullDate = DateFormat('dd.MM.yyyy');
      final period = p.start == p.end
          ? fullDate.format(p.start)
          : 'с ${fullDate.format(p.start)} по ${fullDate.format(p.end)}';
      final count = p.count == 0
          ? 'нет сохранённых отметок'
          : 'выполнений: ${p.count}';
      return '$period, $count';
    }

    return LayoutBuilder(
      key: const ValueKey('task-history-chart'),
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        // Wide chart columns may contain a five-character date or a large
        // count. A labelled horizontal view stays readable at high text scale.
        final columnWidth = scaler.scale(39);
        if (constraints.maxWidth < columnWidth * trend.periods.length ||
            scaler.scale(12) > 16) {
          return Column(
            children: [
              for (final (index, point) in trend.periods.indexed)
                Semantics(
                  label: readable(point),
                  excludeSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Text(label(point.start), style: dateStyle),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FractionallySizedBox(
                              widthFactor: point.count > 0
                                  ? point.count / peak
                                  : 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: tokens.primary.withValues(
                                    alpha: index == trend.periods.length - 1
                                        ? 1
                                        : 0.68,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const SizedBox(height: 6),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          point.count == 0 ? '·' : '${point.count}',
                          style: countStyle,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (index, point) in trend.periods.indexed)
              Expanded(
                child: Semantics(
                  label: readable(point),
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        point.count == 0 ? ' ' : '${point.count}',
                        style: countStyle,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 16,
                        height: point.count == 0
                            ? 2
                            : math.max(3, 37 * point.count / peak),
                        decoration: BoxDecoration(
                          color: point.count == 0
                              ? tokens.line
                              : tokens.primary.withValues(
                                  alpha: index == trend.periods.length - 1
                                      ? 1
                                      : 0.68,
                                ),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        label(point.start),
                        style: index == trend.periods.length - 1
                            ? countStyle
                            : dateStyle,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
