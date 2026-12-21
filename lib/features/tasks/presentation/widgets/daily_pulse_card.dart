import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';

class DailyPulseCard extends StatelessWidget {
  const DailyPulseCard({super.key, required this.summary});
  final TaskDailySummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColors.tokens(context);
    final extraColor = switch (tokens.id) {
      'turquoise' => const Color(0xFFD8BCF4),
      'graphite' => const Color(0xFFB7ADF3),
      _ => tokens.success,
    };
    final hasPlan = summary.planned != 0;
    final planText = hasPlan
        ? '${summary.completed} из ${summary.planned} по плану'
        : 'Сегодня ничего не запланировано';
    final visibleTotal = summary.totalPercent;
    final hasExtra = summary.extraCompleted != 0;
    final next = summary.nextTask;
    final showNext = next != null && !summary.planClosed;
    final nextTime = showNext
        ? '${next.dueTime.hour.toString().padLeft(2, '0')}:${next.dueTime.minute.toString().padLeft(2, '0')}'
        : null;
    return Semantics(
      container: true,
      label:
          'План дня. $planText.'
          '${summary.planPercent == null ? '' : ' ${summary.planPercent} процентов плана.'}'
          '${hasExtra ? ' Выполнено вне плана: ${summary.extraCompleted}.' : ''}'
          '${visibleTotal == null ? '' : ' Всего $visibleTotal процентов.'}'
          '${showNext ? ' Далее в $nextTime: ${next.title}.' : ''}',
      child: ExcludeSemantics(
        child: GlassPanel(
          key: const ValueKey('day-plan-hero'),
          borderRadius: 28,
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
          blurSigma: 0,
          shadowBlurRadius: 0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final landscape =
                  MediaQuery.orientationOf(context) == Orientation.landscape;
              final side = (constraints.maxWidth * .545)
                  .clamp(136, landscape ? 146 : 166)
                  .toDouble();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'План дня',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 21,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  RepaintBoundary(
                    child: _DayDial(
                      key: ValueKey(summary.dayKey),
                      side: side,
                      summary: summary,
                      extraColor: extraColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    planText,
                    textAlign: TextAlign.center,
                    style:
                        (hasPlan
                                ? theme.textTheme.titleMedium
                                : theme.textTheme.bodyMedium)
                            ?.copyWith(
                              color: hasPlan
                                  ? tokens.foreground
                                  : tokens.subdued,
                              fontSize: hasPlan ? 18 : null,
                              fontWeight: hasPlan
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                  ),
                  if (hasExtra) ...[
                    const SizedBox(height: 8),
                    DecoratedBox(
                      decoration: QDoneShape.surface(
                        context,
                        BoxDecoration(
                          color: extraColor.withValues(
                            alpha: tokens.isLight ? .08 : .11,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: extraColor.withValues(
                              alpha: tokens.isLight ? .20 : .25,
                            ),
                          ),
                        ),
                        radius: 12,
                        cut: 16,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          '+${summary.extraCompleted} вне плана${visibleTotal == null ? '' : ' · $visibleTotal% всего'}',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: extraColor,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ] else if (showNext) ...[
                    const SizedBox(height: 4),
                    Text(
                      '$nextTime · ${next.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.subdued,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Fractions {
  const _Fractions(this.plan, this.extra);
  factory _Fractions.of(TaskDailySummary summary) =>
      _Fractions(summary.planFraction, summary.extraFraction);
  final double plan;
  final double extra;
  _Fractions toward(_Fractions next, double t) => _Fractions(
    plan + (next.plan - plan) * t,
    extra + (next.extra - extra) * t,
  );
  @override
  bool operator ==(Object other) =>
      other is _Fractions && other.plan == plan && other.extra == extra;
  @override
  int get hashCode => Object.hash(plan, extra);
}

class _DayDial extends StatefulWidget {
  const _DayDial({
    super.key,
    required this.summary,
    required this.extraColor,
    required this.side,
  });
  final TaskDailySummary summary;
  final Color extraColor;
  final double side;

  @override
  State<_DayDial> createState() => _DayDialState();
}

class _DayDialState extends State<_DayDial>
    with SingleTickerProviderStateMixin {
  late final AnimationController _movement;
  late _Fractions _from;
  late _Fractions _goal;
  bool _reduceMotion = false;
  bool _accentExtra = false;
  bool _mayAccent = false;
  static const _sweep = Cubic(.22, .61, .26, 1);

  @override
  void initState() {
    super.initState();
    _from = _goal = _Fractions.of(widget.summary);
    _movement = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 660),
      value: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion;
    if (_reduceMotion && _movement.isAnimating) _movement.value = 1;
  }

  @override
  void didUpdateWidget(covariant _DayDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    final goal = _Fractions.of(widget.summary);
    final extraTick =
        widget.summary.extraCompleted > oldWidget.summary.extraCompleted &&
        goal.extra > 0;
    if (goal == _goal && !extraTick) return;
    // While ticking, a fast second completion begins at the currently drawn
    // arc, not the old start/end. On mount, everything is already settled.
    _from = _from.toward(_goal, _sweep.transform(_movement.value));
    _mayAccent =
        goal.plan > _goal.plan || goal.extra > _goal.extra || extraTick;
    _accentExtra = goal.extra > _goal.extra || extraTick;
    _goal = goal;
    if (_reduceMotion) {
      _movement.value = 1;
    } else {
      _movement.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _movement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColors.tokens(context);
    final text = widget.summary.planPercent;
    return SizedBox.square(
      key: const ValueKey('day-plan-dial'),
      dimension: widget.side,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: AmbientLayer(
              builder: (_, phase) =>
                  CustomPaint(painter: _DialPilot(phase, tokens.subdued)),
            ),
          ),
          CustomPaint(
            painter: _DialPainter(
              motion: _movement,
              from: _from,
              goal: _goal,
              sweep: _sweep,
              plan: tokens.primary,
              track: tokens.line.withValues(alpha: tokens.isLight ? .53 : .80),
              gauge: tokens.subdued.withValues(
                alpha: tokens.isLight ? .42 : .60,
              ),
              extra: widget.extraColor,
              sheen: tokens.isLight ? Colors.white : const Color(0xFFF9F7FF),
              mayAccent: _mayAccent && !_reduceMotion,
              accentExtra: _accentExtra,
            ),
            child: Padding(
              padding: const EdgeInsets.all(35),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text == null ? '—' : '$text%',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: text == null ? tokens.subdued : tokens.foreground,
                    fontSize: 34,
                    height: 1.10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.motion,
    required this.from,
    required this.goal,
    required this.sweep,
    required this.plan,
    required this.track,
    required this.gauge,
    required this.extra,
    required this.sheen,
    required this.mayAccent,
    required this.accentExtra,
  }) : super(repaint: motion);
  final Animation<double> motion;
  final _Fractions from, goal;
  final Curve sweep;
  final Color plan, track, gauge, extra, sheen;
  final bool mayAccent, accentExtra;
  static const _top = -math.pi / 2;
  static const _turn = 2 * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 13;
    final innerRadius = radius - 14;
    final t = motion.value;
    final amount = from.toward(goal, sweep.transform(t));
    final primaryRect = Rect.fromCircle(center: center, radius: radius);
    final bonusRect = Rect.fromCircle(center: center, radius: innerRadius);
    final strokeWidth = size.shortestSide * .065;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Four stable calibration marks reinforce the wheel without decorative
    // particles, and occupy only the few pixels outside the active arc.
    paint
      ..color = gauge
      ..strokeWidth = 1.15;
    for (var i = 0; i < 4; i++) {
      final a = _top + i * math.pi / 2;
      final axis = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + axis * (radius + strokeWidth / 2 + 2.8),
        center + axis * (radius + strokeWidth / 2 + 5.8),
        paint,
      );
    }

    paint
      ..color = track
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, paint);
    if (amount.plan > 0) {
      paint.color = plan;
      if (amount.plan >= 1) {
        canvas.drawCircle(center, radius, paint);
      } else {
        canvas.drawArc(primaryRect, _top, _turn * amount.plan, false, paint);
      }
    }

    if (amount.extra > .001) {
      // A thinner dashed sweep means additional work, even without color.
      paint
        ..color = track.withValues(alpha: .28)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.butt;
      canvas.drawCircle(center, innerRadius, paint);
      paint
        ..color = extra
        ..strokeWidth = 4.5;
      const spacing = _turn / 24;
      for (var start = 0.0; start < _turn * amount.extra; start += spacing) {
        final sweep = math.min(spacing * .68, _turn * amount.extra - start);
        canvas.drawArc(bonusRect, _top + start, sweep, false, paint);
      }
    }

    if (!mayAccent || t <= 0 || t >= 1) return;
    // A soft pen-like reflection follows the newest leading edge. It fades
    // as the arc comes to rest; there is no ambient or perpetual movement.
    final head = (accentExtra ? amount.extra : amount.plan) * _turn;
    final glint = math.min(head, accentExtra ? .24 : .42);
    if (glint <= .002) return;
    paint
      ..color = sheen.withValues(alpha: .50 * math.sin(math.pi * t))
      ..strokeWidth = accentExtra ? 2 : 3.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      accentExtra ? bonusRect : primaryRect,
      _top + head - glint,
      glint,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      motion != old.motion ||
      from != old.from ||
      goal != old.goal ||
      plan != old.plan ||
      track != old.track ||
      gauge != old.gauge ||
      extra != old.extra ||
      sheen != old.sheen ||
      mayAccent != old.mayAccent ||
      accentExtra != old.accentExtra;
}

/// A single pilot light on its own outer track, never a fake progress value.
class _DialPilot extends CustomPainter {
  _DialPilot(this.phase, this.color) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final a = 2 * math.pi * phase.value - math.pi / 2;
    final ring = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2 - 2,
    );
    canvas.drawArc(
      ring,
      a,
      .19,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6
        ..color = color.withValues(alpha: .64),
    );
  }

  @override
  bool shouldRepaint(_DialPilot old) =>
      phase != old.phase || color != old.color;
}
