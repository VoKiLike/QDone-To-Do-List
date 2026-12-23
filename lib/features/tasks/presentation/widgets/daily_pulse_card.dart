import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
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
    final classic = context.isClassicQDone;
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
              return SizedBox(
                width: constraints.hasBoundedWidth
                    ? constraints.maxWidth
                    : null,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      classic ? 'Прогресс на сегодня' : 'План дня',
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
                        width: classic
                            ? side
                            : math.min(constraints.maxWidth, 450),
                        classic: classic,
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
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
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
                ),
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
    required this.width,
    required this.classic,
  });
  final TaskDailySummary summary;
  final Color extraColor;
  final double side, width;
  final bool classic;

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
    return SizedBox(
      key: const ValueKey('day-plan-dial'),
      width: widget.width,
      height: widget.side,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (widget.classic)
            RepaintBoundary(
              child: AmbientLayer(
                trackViewport: true,
                period: const Duration(milliseconds: 6500),
                builder: (_, phase) => CustomPaint(
                  key: const ValueKey('day-classic-ring'),
                  painter: _ClassicRing(
                    phase,
                    _movement,
                    _from,
                    _goal,
                    _sweep,
                    tokens,
                  ),
                ),
              ),
            )
          else ...[
            // Relief breaths and completion ink are separate layers. A quiet
            // animation never forces a re-layout/repaint of the number or text.
            RepaintBoundary(
              child: AmbientLayer(
                trackViewport: true,
                period: const Duration(seconds: 9),
                builder: (_, phase) => CustomPaint(
                  key: const ValueKey('day-route-relief'),
                  painter: _ReliefLight(phase, tokens),
                ),
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('day-route-ink'),
                painter: _ItineraryInk(
                  _movement,
                  _from,
                  _goal,
                  _sweep,
                  widget.summary.planned,
                  tokens,
                  widget.extraColor,
                  _mayAccent && !_reduceMotion,
                  _accentExtra,
                ),
              ),
            ),
          ],
          Center(
            child: SizedBox(
              width: widget.classic ? widget.width * .53 : widget.width * .43,
              height: widget.side * .45,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text == null ? '—' : '$text%',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: text == null ? tokens.subdued : tokens.foreground,
                    fontSize: widget.classic ? 34 : 43,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.5,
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

// The new dashboard uses one open contour with a departure and arrival gate:
// milestones represent actual scheduled tasks, not elapsed clock time. A
// parallel, narrower inner lane represents completed work from other days.
// Geometry, samples and contour metrics are retained in a shared 320×148
// coordinate system. Painting scales *uniformly* even on narrow devices.
class _RouteMap {
  _RouteMap._();
  static const center = Offset(160, 74);
  static final route = Path()
    ..moveTo(109, 120)
    ..cubicTo(80, 128, 45, 122, 34, 109)
    ..cubicTo(13, 85, 32, 63, 54, 53)
    ..cubicTo(96, 35, 108, 11, 155, 12)
    ..cubicTo(194, 12, 208, 29, 248, 32)
    ..cubicTo(292, 35, 310, 59, 286, 83)
    ..cubicTo(272, 98, 248, 95, 231, 106)
    ..cubicTo(200, 125, 185, 143, 143, 129)
    ..quadraticBezierTo(134, 126, 128, 125);
  static final metric = route.computeMetrics().first;
  static Path scaled(double f) => route.transform(
    Matrix4.diagonal3Values(f, f, 1).storage
      ..[12] = center.dx * (1 - f)
      ..[13] = center.dy * (1 - f),
  );
  static final flank = <Path>[scaled(1.055), scaled(1.107), scaled(1.16)];
  static final flankMetrics = flank
      .map((p) => p.computeMetrics().first)
      .toList();
  static final inner = scaled(.79);
  // Fine cuts along the front wall make a routed instrument instead of a
  // flat progress outline. One cached path, never one widget per tick.
  static final bevelCuts = _buildCuts();
  static Path _buildCuts() {
    final path = Path();
    for (var i = 1; i < 76; i++) {
      final tangent = metric.getTangentForOffset(metric.length * i / 76);
      if (tangent == null || tangent.position.dy < 81) continue;
      final p = tangent.position;
      path
        ..moveTo(p.dx, p.dy + 2)
        ..lineTo(p.dx + 1.6, p.dy + 6);
    }
    return path;
  }

  static final innerMetric = inner.computeMetrics().first;
  static const dashCount = 30;
  static final dashLength = innerMetric.length / dashCount;
  static final dashes = List<Path>.generate(
    dashCount,
    (i) => innerMetric.extractPath(dashLength * i, dashLength * (i + .58)),
    growable: false,
  );

  static void begin(Canvas canvas, Size size) {
    final s = math.min(size.width / 320, size.height / 148);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s);
    canvas.translate(-center.dx, -center.dy);
  }
}

// The slow mineral-like highlight is a reflection in three contour lines,
// not a progress marker. It changes no values or accessibility announcements.
class _ReliefLight extends CustomPainter {
  _ReliefLight(this.phase, this.tokens) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final QDoneThemeTokens tokens;
  final _ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    _RouteMap.begin(canvas, size);
    for (var i = 0; i < _RouteMap.flank.length; i++) {
      final metric = _RouteMap.flankMetrics[i];
      final t = (phase.value + .013 * i) % 1;
      _ink
        ..strokeWidth = i == 0 ? 1.15 : .85
        ..color = tokens.subdued.withValues(alpha: .18 - .045 * i);
      canvas.drawPath(_RouteMap.flank[i], _ink);
      // A soft pass comes and goes without ever reversing or snapping at
      // the ends of the open route. Finite path extraction count (3).
      final end = math.min(1.0, t * 1.24);
      final start = math.max(0.0, t * 1.24 - .24);
      if (end > start) {
        _ink.color = tokens.secondary.withValues(
          alpha: (.50 - .095 * i) * math.sin(t * math.pi),
        );
        canvas.drawPath(
          metric.extractPath(start * metric.length, end * metric.length),
          _ink,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReliefLight old) =>
      phase != old.phase || tokens != old.tokens;
}

class _ItineraryInk extends CustomPainter {
  _ItineraryInk(
    this.motion,
    this.from,
    this.goal,
    this.sweep,
    this.stops,
    this.tokens,
    this.extraColor,
    this.accent,
    this.accentExtra,
  ) : super(repaint: motion);
  final Animation<double> motion;
  final _Fractions from, goal;
  final Curve sweep;
  final int stops;
  final QDoneThemeTokens tokens;
  final Color extraColor;
  final bool accent, accentExtra;
  final _pen = Paint()..isAntiAlias = true;
  // The marks depend on the plan's task count, never on this frame's %
  // or on the screen dimensions (the canvas is scaled as a unit). During
  // a 660 ms completion sweep, don't perform up to 12 native tangent lookups
  // on every display refresh. Storage stays bounded even for a long list.
  late final List<({int slot, Offset position})> _marks = _measureMarks();
  List<({int slot, Offset position})> _measureMarks() {
    final count = stops.clamp(0, 12);
    final metric = _RouteMap.metric;
    final marks = <({int slot, Offset position})>[];
    for (var i = 1; i <= count; i++) {
      final slot = (i * stops / count).ceil();
      final tangent = metric.getTangentForOffset(metric.length * slot / stops);
      if (tangent != null) marks.add((slot: slot, position: tangent.position));
    }
    return marks;
  }

  late final _surface = LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    colors: [
      tokens.primary,
      tokens.secondary,
      Color.lerp(tokens.primary, tokens.foreground, .3)!,
      tokens.primary,
    ],
    stops: const [0, .38, .72, 1],
  ).createShader(const Rect.fromLTWH(20, 10, 280, 125));

  @override
  void paint(Canvas canvas, Size size) {
    _RouteMap.begin(canvas, size);
    final m = _RouteMap.metric;
    final t = motion.value;
    final amount = from.toward(goal, sweep.transform(t));
    final progress = amount.plan.clamp(0.0, 1.0);
    final length = m.length * progress;
    _pen
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 8.5
      ..color = Color.alphaBlend(
        tokens.line.withValues(alpha: .70),
        tokens.surface,
      );
    canvas.save();
    canvas.translate(0, 3.8);
    canvas.drawPath(_RouteMap.route, _pen);
    canvas.restore();
    _pen
      ..strokeWidth = .7
      ..color = tokens.subdued.withValues(alpha: .30);
    canvas.drawPath(_RouteMap.bevelCuts, _pen);
    _pen
      ..strokeWidth = 6.5
      ..color = Color.alphaBlend(
        tokens.line.withValues(alpha: tokens.isLight ? .46 : .84),
        tokens.surface,
      );
    canvas.drawPath(_RouteMap.route, _pen);
    if (length > .001) {
      final active = progress >= 1 ? _RouteMap.route : m.extractPath(0, length);
      _pen
        ..color = Colors.white
        ..shader = _surface;
      canvas.drawPath(active, _pen);
      _pen
        ..shader = null
        ..strokeWidth = .75
        ..color = tokens.surface.withValues(alpha: .50);
      canvas.drawPath(active, _pen);
    }
    // Draw selected task milestones. At large counts, retain representative
    // real task boundaries; avoid 100 overlapping dots on a short rail.
    final finished = progress * stops;
    for (final mark in _marks) {
      _pen
        ..style = PaintingStyle.fill
        ..color = mark.slot <= finished + 1e-6 ? tokens.primary : tokens.line;
      canvas.drawCircle(mark.position, 4.2, _pen);
      _pen.color = tokens.surface;
      canvas.drawCircle(mark.position, 1.9, _pen);
    }
    // With no plan, this is a quiet outline. No artificial progress or
    // active location is presented.
    if (stops > 0) {
      final pos = m.getTangentForOffset(length)?.position;
      if (pos != null) {
        final pulse = accent && !accentExtra ? math.sin(t * math.pi) : 0.0;
        _pen
          ..style = PaintingStyle.fill
          ..color = tokens.primary.withValues(alpha: .13 + .18 * pulse);
        canvas.drawCircle(pos, 8.5 + 2.5 * pulse, _pen);
        _pen.color = tokens.primary;
        canvas.drawCircle(pos, 5.2, _pen);
        _pen.color = tokens.surface;
        canvas.drawCircle(pos, 2.2, _pen);
      }
    }
    if (amount.extra > .001) {
      final bonus = _RouteMap.innerMetric;
      final end = bonus.length * amount.extra.clamp(0.0, 1.0);
      _pen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = extraColor.withValues(alpha: .22);
      canvas.drawPath(_RouteMap.inner, _pen);
      _pen
        ..color = extraColor
        ..strokeWidth = 3.2;
      // The solid main and dotted secondary rail stay distinct without color.
      final step = _RouteMap.dashLength;
      for (var i = 0; i < _RouteMap.dashCount; i++) {
        final d = i * step;
        if (d >= end) break;
        // Only the leading, partially filled dash needs a new path.
        canvas.drawPath(
          d + .58 * step <= end
              ? _RouteMap.dashes[i]
              : bonus.extractPath(d, end),
          _pen,
        );
      }
      final pos = bonus.getTangentForOffset(end)?.position;
      if (pos != null) {
        final pulse = accent && accentExtra ? math.sin(t * math.pi) : 0;
        final r = 3.3 + pulse * 1.6;
        _pen.style = PaintingStyle.fill;
        canvas.drawPath(
          Path()
            ..moveTo(pos.dx - r, pos.dy)
            ..lineTo(pos.dx, pos.dy - r)
            ..lineTo(pos.dx + r, pos.dy)
            ..lineTo(pos.dx, pos.dy + r)
            ..close(),
          _pen,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ItineraryInk old) =>
      motion != old.motion ||
      from != old.from ||
      goal != old.goal ||
      stops != old.stops ||
      tokens != old.tokens ||
      old.extraColor != extraColor ||
      accent != old.accent ||
      accentExtra != old.accentExtra;
}

// The classic 0.5.12 radial dial, with a rotating reflected light and the
// optional outer bonus ring. One painter, cached static sweep shaders and
// repaint-only listeners replace the old per-frame widget/tween construction.
class _ClassicRing extends CustomPainter {
  _ClassicRing(
    this.phase,
    this.motion,
    this.from,
    this.goal,
    this.sweep,
    this.tokens,
  ) : super(repaint: Listenable.merge([phase, motion]));
  final ValueNotifier<double> phase;
  final Animation<double> motion;
  final _Fractions from, goal;
  final Curve sweep;
  final QDoneThemeTokens tokens;
  Size? _size;
  ui.Shader? _planShader, _bonusShader, _lightShader;
  final _ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    const start = -math.pi / 2;
    const turn = 2 * math.pi;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 16;
    final rect = Rect.fromCircle(center: c, radius: r);
    final extra = Rect.fromCircle(center: c, radius: r + 8);
    final pilot = Rect.fromCircle(center: Offset.zero, radius: r - 10);
    if (_size != size) {
      _size = size;
      _planShader = SweepGradient(
        colors: [
          tokens.secondary,
          tokens.primary,
          tokens.tertiary,
          tokens.secondary,
        ],
        transform: const GradientRotation(start),
      ).createShader(rect);
      _bonusShader = SweepGradient(
        colors: [
          tokens.warning,
          tokens.tertiary,
          tokens.success,
          tokens.warning,
        ],
        transform: const GradientRotation(start),
      ).createShader(extra);
      _lightShader = SweepGradient(
        colors: [
          tokens.primary.withValues(alpha: 0),
          tokens.primary,
          tokens.secondary.withValues(alpha: 0),
        ],
        endAngle: math.pi * .76,
      ).createShader(pilot);
    }
    final amount = from.toward(goal, sweep.transform(motion.value));
    _ink
      ..shader = null
      ..strokeWidth = 10
      ..color = tokens.line.withValues(alpha: .55);
    canvas.drawCircle(c, r, _ink);
    if (amount.plan > 0) {
      _ink
        ..color = tokens.primary.withValues(alpha: .16)
        ..strokeWidth = 15;
      canvas.drawArc(rect, start, turn * amount.plan, false, _ink);
      _ink
        ..color = Colors.white
        ..shader = _planShader
        ..strokeWidth = 9.5;
      canvas.drawArc(rect, start, turn * amount.plan, false, _ink);
    }
    if (amount.extra > 0) {
      _ink
        ..color = Colors.white
        ..shader = _bonusShader
        ..strokeWidth = 4.5;
      canvas.drawArc(extra, start, turn * amount.extra, false, _ink);
    }
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(start + turn * phase.value);
    _ink
      ..color = Colors.white
      ..shader = _lightShader
      ..strokeWidth = 2.7;
    canvas.drawArc(pilot, 0, math.pi * .76, false, _ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ClassicRing old) =>
      phase != old.phase ||
      motion != old.motion ||
      from != old.from ||
      goal != old.goal ||
      tokens != old.tokens;
}
