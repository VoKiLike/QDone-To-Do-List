import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/app_fonts.dart';

OverlayEntry? _activeAchievementEntry;
final math.Random _phraseRandom = math.Random();
int _lastPhraseIndex = -1;

const List<String> _overGoalPhrases = <String>[
  'Ты вышел за пределы плана',
  'Сегодня ты сильнее расписания',
  'Ещё один шаг сверх ожидаемого',
  'Больше цели, меньше сомнений',
  'Так выглядит настоящий прогресс',
  'Ты создаёшь запас энергии для себя',
  'День уже стал результативнее',
  'План позади, а движение продолжается',
];

const List<String> _completionPhrases = <String>[
  'Отличный шаг вперёд',
  'Ритм найден, продолжай',
  'Ещё одна задача стала результатом',
  'Спокойно, точно, выполнено',
  'Ты укрепляешь свой прогресс',
  'Движение важнее идеального темпа',
];

void showDailyAchievementOverlay(
  BuildContext context, {
  required int completed,
  required int planned,
  required int extraCompleted,
}) {
  _activeAchievementEntry?.remove();
  _activeAchievementEntry = null;

  final overlay = Overlay.of(context, rootOverlay: true);
  final phrase = _nextPhrase(extraCompleted > 0);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _DailyAchievementOverlay(
      completed: completed,
      planned: planned,
      extraCompleted: extraCompleted,
      phrase: phrase,
      onDismissed: () {
        if (!identical(_activeAchievementEntry, entry)) {
          return;
        }
        _activeAchievementEntry = null;
        entry.remove();
      },
    ),
  );
  _activeAchievementEntry = entry;
  overlay.insert(entry);
}

String _nextPhrase(bool overGoal) {
  final phrases = overGoal ? _overGoalPhrases : _completionPhrases;
  var index = _phraseRandom.nextInt(phrases.length);
  if (phrases.length > 1 && index == _lastPhraseIndex) {
    index = (index + 1) % phrases.length;
  }
  _lastPhraseIndex = index;
  return phrases[index];
}

class _DailyAchievementOverlay extends StatefulWidget {
  const _DailyAchievementOverlay({
    required this.completed,
    required this.planned,
    required this.extraCompleted,
    required this.phrase,
    required this.onDismissed,
  });

  final int completed;
  final int planned;
  final int extraCompleted;
  final String phrase;
  final VoidCallback onDismissed;

  @override
  State<_DailyAchievementOverlay> createState() =>
      _DailyAchievementOverlayState();
}

class _DailyAchievementOverlayState extends State<_DailyAchievementOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3800),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            widget.onDismissed();
          }
        });
    _opacity = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0,
          end: 1,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 9,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1), weight: 78),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1,
          end: 0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 13,
      ),
    ]).animate(_controller);
    _slide = TweenSequence<Offset>(<TweenSequenceItem<Offset>>[
      TweenSequenceItem(
        tween: Tween<Offset>(
          begin: const Offset(0, -0.48),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 13,
      ),
      TweenSequenceItem(tween: ConstantTween<Offset>(Offset.zero), weight: 74),
      TweenSequenceItem(
        tween: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(0, -0.24),
        ).chain(CurveTween(curve: Curves.easeInCubic)),
        weight: 13,
      ),
    ]).animate(_controller);
    _scale = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.95,
          end: 1,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 15,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1), weight: 85),
    ]).animate(_controller);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduceMotion) {
        _controller.duration = const Duration(milliseconds: 2400);
      }
      _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    final overGoal = widget.extraCompleted > 0;
    final metric = overGoal
        ? '+${widget.extraCompleted}'
        : '${widget.completed}/${widget.planned}';
    final details = widget.planned <= 0
        ? 'Внеплановая задача стала результатом'
        : overGoal
        ? '${widget.completed} из ${widget.planned} выполнено сегодня'
        : _completionMessage(widget.completed, widget.planned);
    final primary = tokens.primary;
    final secondary = tokens.tertiary;
    final celebration = tokens.success;

    return Positioned(
      left: 14,
      right: 14,
      top: MediaQuery.paddingOf(context).top + 10,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return FadeTransition(
              opacity: _opacity,
              child: SlideTransition(
                position: _slide,
                child: ScaleTransition(scale: _scale, child: child),
              ),
            );
          },
          child: Semantics(
            liveRegion: true,
            label: '${widget.phrase}. $details',
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(25),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: primary.withValues(
                      alpha: tokens.isLight ? 0.2 : 0.3,
                    ),
                    blurRadius: 30,
                    spreadRadius: 1,
                    offset: const Offset(0, 10),
                  ),
                  BoxShadow(
                    color: secondary.withValues(alpha: 0.18),
                    blurRadius: 22,
                    offset: const Offset(10, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(25),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        tokens.elevatedSurface,
                        Color.alphaBlend(
                          primary.withValues(
                            alpha: tokens.isLight ? 0.14 : 0.2,
                          ),
                          tokens.surface,
                        ),
                        Color.alphaBlend(
                          secondary.withValues(
                            alpha: tokens.isLight ? 0.12 : 0.18,
                          ),
                          tokens.surface,
                        ),
                      ],
                    ),
                    border: Border.all(
                      color: primary.withValues(
                        alpha: tokens.isLight ? 0.72 : 0.62,
                      ),
                      width: 1.2,
                    ),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        left: 44,
                        right: 44,
                        top: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: <Color>[
                                primary.withValues(alpha: 0),
                                primary,
                                celebration,
                                secondary,
                                secondary.withValues(alpha: 0),
                              ],
                            ),
                          ),
                          child: const SizedBox(height: 2),
                        ),
                      ),
                      Positioned(
                        right: -18,
                        top: -28,
                        child: _CelebrationOrb(
                          color: secondary.withValues(alpha: 0.15),
                          size: 92,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(13, 12, 14, 12),
                        child: Row(
                          children: <Widget>[
                            _AchievementEmblem(
                              primary: primary,
                              secondary: secondary,
                              celebration: celebration,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    'QDONE MOMENT',
                                    style: TextStyle(
                                      color: primary,
                                      decoration: TextDecoration.none,
                                      fontFamily: AppFonts.brand,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.7,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    widget.phrase,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          color: tokens.foreground,
                                          fontWeight: FontWeight.w900,
                                          height: 1.16,
                                        ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    details,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: tokens.subdued,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 9),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: <Color>[
                                    celebration.withValues(alpha: 0.24),
                                    primary.withValues(alpha: 0.2),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                  color: celebration.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                child: Text(
                                  metric,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        color: tokens.foreground,
                                        fontWeight: FontWeight.w900,
                                        fontFeatures: const <FontFeature>[
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AchievementEmblem extends StatelessWidget {
  const _AchievementEmblem({
    required this.primary,
    required this.secondary,
    required this.celebration,
  });

  final Color primary;
  final Color secondary;
  final Color celebration;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 52,
      child: CustomPaint(
        painter: _AchievementEmblemPainter(
          primary: primary,
          secondary: secondary,
          celebration: celebration,
        ),
      ),
    );
  }
}

class _AchievementEmblemPainter extends CustomPainter {
  const _AchievementEmblemPainter({
    required this.primary,
    required this.secondary,
    required this.celebration,
  });

  final Color primary;
  final Color secondary;
  final Color celebration;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final bounds = Offset.zero & size;
    final halo = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          celebration.withValues(alpha: 0.32),
          primary.withValues(alpha: 0.16),
          primary.withValues(alpha: 0),
        ],
      ).createShader(bounds);
    canvas.drawCircle(center, 25, halo);

    final ring = Paint()
      ..shader = SweepGradient(
        colors: <Color>[primary, celebration, secondary, primary],
      ).createShader(bounds)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(center, 18, ring);

    final core = Path()
      ..moveTo(center.dx, center.dy - 12)
      ..lineTo(center.dx + 6, center.dy - 4)
      ..lineTo(center.dx + 13, center.dy)
      ..lineTo(center.dx + 6, center.dy + 4)
      ..lineTo(center.dx, center.dy + 13)
      ..lineTo(center.dx - 5, center.dy + 4)
      ..lineTo(center.dx - 12, center.dy)
      ..lineTo(center.dx - 5, center.dy - 4)
      ..close();
    final corePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[celebration, primary, secondary],
      ).createShader(bounds);
    canvas.drawPath(core, corePaint);

    final check = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final checkPath = Path()
      ..moveTo(center.dx - 5, center.dy)
      ..lineTo(center.dx - 1, center.dy + 4)
      ..lineTo(center.dx + 7, center.dy - 5);
    canvas.drawPath(checkPath, check);

    _drawSpark(canvas, const Offset(43, 9), 3.5, secondary);
    _drawSpark(canvas, const Offset(8, 13), 2.7, celebration);
    _drawSpark(canvas, const Offset(42, 40), 2.4, primary);
  }

  void _drawSpark(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + radius * 0.42, center.dy - radius * 0.42)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx + radius * 0.42, center.dy + radius * 0.42)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - radius * 0.42, center.dy + radius * 0.42)
      ..lineTo(center.dx - radius, center.dy)
      ..lineTo(center.dx - radius * 0.42, center.dy - radius * 0.42)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _AchievementEmblemPainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.celebration != celebration;
  }
}

class _CelebrationOrb extends StatelessWidget {
  const _CelebrationOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

String _completionMessage(int completed, int planned) {
  if (planned <= 0) {
    return 'Незапланированный шаг тоже считается';
  }
  if (completed >= planned) {
    return 'План на день выполнен';
  }
  final remaining = planned - completed;
  return 'Осталось $remaining ${_taskWord(remaining)}';
}

String _taskWord(int count) {
  final lastTwo = count % 100;
  if (lastTwo >= 11 && lastTwo <= 14) {
    return 'задач';
  }
  return switch (count % 10) {
    1 => 'задача',
    2 || 3 || 4 => 'задачи',
    _ => 'задач',
  };
}
