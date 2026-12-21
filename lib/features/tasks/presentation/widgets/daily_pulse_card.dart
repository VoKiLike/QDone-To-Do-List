import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';

class DailyPulseCard extends StatelessWidget {
  const DailyPulseCard({super.key, required this.summary});

  final TaskDailySummary summary;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    final planned = summary.plannedTotal;
    final double progress = planned == 0
        ? (summary.completed == 0
              ? 0.0
              : 1.0 + math.min(summary.completed * 0.25, 1).toDouble())
        : summary.completed / planned;
    final percent = planned == 0
        ? (summary.completed == 0 ? 0 : 100)
        : (progress * 100).round();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final overGoal = summary.isOverGoal;

    return Semantics(
      container: true,
      label:
          'Прогресс на сегодня: $percent процентов. '
          'Выполнено ${summary.completed} из $planned задач.'
          '${overGoal ? ' Сверх плана ${summary.extraCompleted}.' : ''}',
      child: GlassPanel(
        borderRadius: 32,
        padding: EdgeInsets.zero,
        shadowBlurRadius: 10,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(31),
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              Positioned(
                right: -56,
                top: -74,
                child: _AmbientOrb(
                  size: 174,
                  color: tokens.primary.withValues(
                    alpha: tokens.isLight ? 0.09 : 0.12,
                  ),
                ),
              ),
              Positioned(
                left: -54,
                bottom: -82,
                child: _AmbientOrb(
                  size: 158,
                  color: tokens.secondary.withValues(
                    alpha: tokens.isLight ? 0.07 : 0.1,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Column(
                  children: <Widget>[
                    Text(
                      'Прогресс на сегодня',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: tokens.subdued,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: progress),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 760),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) {
                        return _DailyProgressRing(
                          progress: value,
                          centerLabel: planned == 0 && summary.completed > 0
                              ? '+${summary.completed}'
                              : '$percent%',
                          tokens: tokens,
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      planned == 0 && summary.completed == 0
                          ? 'Задач на сегодня нет'
                          : overGoal
                          ? 'Сверх дневного плана'
                          : 'Выполнено задач',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: tokens.subdued,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      planned == 0 && summary.completed == 0
                          ? 'Свободный день'
                          : '${summary.completed} из $planned',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: overGoal ? tokens.warning : tokens.foreground,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (overGoal) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '+${summary.extraCompleted} поверх цели',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: tokens.warning,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DailyProgressRing extends StatefulWidget {
  const _DailyProgressRing({
    required this.progress,
    required this.centerLabel,
    required this.tokens,
  });

  final double progress;
  final String centerLabel;
  final QDoneThemeTokens tokens;

  @override
  State<_DailyProgressRing> createState() => _DailyProgressRingState();
}

class _DailyProgressRingState extends State<_DailyProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6500),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion == _reduceMotion) {
      if (!reduceMotion && !_rotationController.isAnimating) {
        _rotationController.repeat();
      }
      return;
    }
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _rotationController
        ..stop()
        ..value = 0;
    } else {
      _rotationController.repeat();
    }
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: 132,
        child: CustomPaint(
          key: const Key('daily-progress-ring'),
          painter: _ProgressRingPainter(
            progress: widget.progress,
            tokens: widget.tokens,
            rotation: _rotationController,
          ),
          child: Center(
            child: Text(
              widget.centerLabel,
              key: const Key('daily-progress-percent'),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: widget.tokens.foreground,
                fontWeight: FontWeight.w900,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  _ProgressRingPainter({
    required this.progress,
    required this.tokens,
    required this.rotation,
  }) : super(repaint: rotation);

  final double progress;
  final QDoneThemeTokens tokens;
  final Animation<double> rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final normalized = progress.clamp(0.0, 1.0);
    final overflow = math.max(0.0, progress - 1);
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 28) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const startAngle = -math.pi / 2;
    final sweepAngle = math.pi * 2 * normalized;

    final trackPaint = Paint()
      ..color = tokens.line.withValues(alpha: tokens.isLight ? 0.42 : 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (normalized > 0) {
      final colors = <Color>[tokens.secondary, tokens.primary, tokens.tertiary];
      final gradient = SweepGradient(
        colors: colors,
        transform: const GradientRotation(startAngle),
      );

      final glowPaint = Paint()
        ..shader = SweepGradient(
          colors: colors.map((color) => color.withValues(alpha: 0.15)).toList(),
          transform: const GradientRotation(startAngle),
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 17
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, sweepAngle, false, glowPaint);

      final progressPaint = Paint()
        ..shader = gradient.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, sweepAngle, false, progressPaint);
    }

    if (overflow > 0) {
      final overflowRadius = radius + 8;
      final overflowRect = Rect.fromCircle(
        center: center,
        radius: overflowRadius,
      );
      final overflowSweep = math.pi * 2 * overflow.clamp(0.08, 1.0);
      final overflowColors = <Color>[
        tokens.warning,
        tokens.tertiary,
        tokens.success,
        tokens.warning,
      ];
      final overflowGlow = Paint()
        ..shader = SweepGradient(
          colors: overflowColors
              .map((color) => color.withValues(alpha: 0.25))
              .toList(),
          transform: const GradientRotation(startAngle),
        ).createShader(overflowRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 13
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        overflowRect,
        startAngle,
        overflowSweep,
        false,
        overflowGlow,
      );
      final overflowPaint = Paint()
        ..shader = SweepGradient(
          colors: overflowColors,
          transform: const GradientRotation(startAngle),
        ).createShader(overflowRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        overflowRect,
        startAngle,
        overflowSweep,
        false,
        overflowPaint,
      );
    }

    final accentStart = startAngle + math.pi * 2 * rotation.value;
    final accentRadius = radius - 9;
    final accentRect = Rect.fromCircle(center: center, radius: accentRadius);
    final accentColors = <Color>[
      tokens.primary.withValues(alpha: 0),
      tokens.primary,
      tokens.secondary,
      tokens.tertiary.withValues(alpha: 0),
    ];
    final accentGlow = Paint()
      ..shader = SweepGradient(
        colors: accentColors
            .map((color) => color.withValues(alpha: color.a * 0.24))
            .toList(),
        transform: GradientRotation(accentStart),
      ).createShader(accentRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(accentRect, accentStart, math.pi * 0.76, false, accentGlow);
    final accentPaint = Paint()
      ..shader = SweepGradient(
        colors: accentColors,
        transform: GradientRotation(accentStart),
      ).createShader(accentRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(accentRect, accentStart, math.pi * 0.76, false, accentPaint);
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.tokens != tokens;
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}
