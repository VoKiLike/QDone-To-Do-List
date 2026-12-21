import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

/// The router can switch tabs or leave the task while a receipt is on screen.
/// Only a freshly committed in-app action reaches this host (never alarms).
class TaskCompletionBannerHost extends ConsumerStatefulWidget {
  const TaskCompletionBannerHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<TaskCompletionBannerHost> createState() =>
      _TaskCompletionBannerHostState();
}

enum _NoticeDirection { up, left, right }

enum _SwipeAxis { horizontal, up, blocked }

typedef _Pose = ({Offset shift, double opacity});

class _TaskCompletionBannerHostState
    extends ConsumerState<TaskCompletionBannerHost>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _entrance;
  late final AnimationController _move;
  late final CurvedAnimation _entranceCurve;
  late final Animation<Offset> _slide;
  final _receiptBox = GlobalKey();
  final _touches = <int>{};
  static const _rest = (shift: Offset.zero, opacity: 1.0);
  final _pose = ValueNotifier<_Pose>(_rest);
  _Pose _beginMove = _rest;
  _Pose _endMove = _rest;
  TaskCompletionFeedback? _visible;
  Timer? _timer;
  int _phraseIndex = 0;
  bool _isUndoing = false;
  bool _undoUnavailable = false;
  bool _exiting = false;
  bool _accessNavigation = false;
  bool _reducedMotion = false;
  bool _panning = false;
  _SwipeAxis? _swipeAxis;
  Offset _panPosition = Offset.zero;
  Offset _panOrigin = Offset.zero;

  static const _confirmed = [
    'Готово. Одним делом меньше.',
    'Есть результат.',
    'Хороший шаг.',
    'Дело сделано.',
  ];
  static const _beyond = [
    'Хороший ход. Сверх плана.',
    'План закрыт, и ещё шаг.',
    'Даже больше, чем в плане.',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _entrance =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) _armTimer();
        });
    _entranceCurve = CurvedAnimation(
      parent: _entrance,
      curve: Curves.easeOutCubic,
    );
    _slide = Tween(
      begin: const Offset(0, -.38),
      end: Offset.zero,
    ).animate(_entranceCurve);
    _move = AnimationController(vsync: this)
      ..addListener(() {
        final progress = Curves.easeOutCubic.transform(_move.value);
        _pose.value = (
          shift: Offset.lerp(_beginMove.shift, _endMove.shift, progress)!,
          opacity: lerpDouble(_beginMove.opacity, _endMove.opacity, progress)!,
        );
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAccessibility();
  }

  @override
  void didChangeAccessibilityFeatures() {
    // iOS reports reduceMotion independently of disableAnimations.
    setState(_updateAccessibility);
  }

  void _updateAccessibility() {
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion;
    if (accessible == _accessNavigation && reduced == _reducedMotion) return;
    _accessNavigation = accessible;
    _reducedMotion = reduced;
    if (reduced && _visible != null) {
      _move.stop();
      _pose.value = _rest;
      if (_exiting) _visible = null;
      _entrance.value = 1;
    }
    _armTimer();
  }

  void _present(TaskCompletionFeedback? event) {
    _timer?.cancel();
    if (event == null) {
      final visible = _visible;
      if (visible != null) unawaited(_dismiss(visible));
      return;
    }
    _move.stop();
    _touches.clear();
    _pose.value = _rest;
    setState(() {
      _visible = event;
      _phraseIndex++;
      _isUndoing = false;
      _undoUnavailable = false;
      _exiting = false;
      _panning = false;
    });
    if (_reducedMotion) {
      _entrance.value = 1;
      _armTimer();
    } else {
      _entrance.forward(from: 0);
    }
  }

  void _armTimer() {
    _timer?.cancel();
    final visible = _visible;
    // TalkBack/VoiceOver users should not lose the actionable receipt while
    // reading it. They can undo or use the standard accessibility dismiss.
    if (visible == null ||
        _accessNavigation ||
        _isUndoing ||
        _panning ||
        _touches.isNotEmpty ||
        _move.isAnimating ||
        _exiting ||
        !_entrance.isCompleted) {
      return;
    }
    _timer = Timer(const Duration(seconds: 3), () => _dismiss(visible));
  }

  Future<void> _animateTo(_Pose target, Duration duration) {
    _beginMove = _pose.value;
    _endMove = target;
    _move.duration = duration;
    return _move.forward(from: 0).orCancel;
  }

  Future<void> _dismiss(
    TaskCompletionFeedback event, [
    _NoticeDirection direction = _NoticeDirection.up,
  ]) async {
    if (!identical(_visible, event) || _exiting) return;
    _timer?.cancel();
    if (_reducedMotion) {
      setState(() => _visible = null);
      return;
    }
    setState(() {
      _exiting = true;
      _panning = false;
    });
    final viewport = MediaQuery.sizeOf(context);
    final box = _receiptBox.currentContext?.findRenderObject();
    final width = box is RenderBox && box.hasSize
        ? box.size.width
        : viewport.width;
    final height = box is RenderBox && box.hasSize ? box.size.height : 110.0;
    final toSide = math.max(
      (viewport.width + width) / 2 + 12,
      _pose.value.shift.dx.abs() + 18,
    );
    final toTop = math.max(
      MediaQuery.paddingOf(context).top + height + 12,
      -_pose.value.shift.dy + 18,
    );
    final target = switch (direction) {
      _NoticeDirection.up => Offset(0, -toTop),
      _NoticeDirection.left => Offset(-toSide, 0),
      _NoticeDirection.right => Offset(toSide, 0),
    };
    try {
      await _animateTo((
        shift: target,
        opacity: 0,
      ), const Duration(milliseconds: 185));
    } on TickerCanceled {
      return;
    }
    if (mounted && identical(_visible, event)) setState(() => _visible = null);
  }

  void _fingerDown(PointerDownEvent event) {
    _touches.add(event.pointer);
    // Do not race a user who put a finger on Undo just before the deadline.
    _timer?.cancel();
  }

  void _fingerUp(PointerEvent event) {
    if (_touches.remove(event.pointer)) _armTimer();
  }

  void _startPan(TaskCompletionFeedback event) {
    if (!identical(_visible, event) || _exiting || _isUndoing) return;
    _timer?.cancel();
    _move.stop();
    _panning = true;
    _swipeAxis = null;
    _panPosition = Offset.zero;
    _panOrigin = _pose.value.shift;
    if (!_entrance.isCompleted) _entrance.value = 1;
  }

  void _panBy(Offset delta) {
    if (!_panning) return;
    _panPosition += delta;
    if (_swipeAxis == null && _panPosition.distance >= 6) {
      _swipeAxis = _panPosition.dx.abs() >= _panPosition.dy.abs()
          ? _SwipeAxis.horizontal
          : _panPosition.dy < 0
          ? _SwipeAxis.up
          : _SwipeAxis.blocked;
    }
    if (_reducedMotion) return;
    final displacement = _panOrigin + _panPosition;
    final shift = switch (_swipeAxis) {
      _SwipeAxis.horizontal => Offset(displacement.dx, 0),
      _SwipeAxis.up => Offset(0, math.min(0, displacement.dy)),
      _ => Offset.zero,
    };
    _pose.value = (
      shift: shift,
      opacity: 1 - (shift.distance / 340).clamp(0.0, .33),
    );
  }

  void _finishPan(TaskCompletionFeedback event, Offset velocity) {
    if (!_panning || !identical(_visible, event)) return;
    _panning = false;
    _NoticeDirection? direction;
    if (_swipeAxis == _SwipeAxis.horizontal) {
      final dx = _panPosition.dx;
      if (dx.abs() >= 58 || (dx.abs() >= 18 && velocity.dx * dx.sign >= 720)) {
        direction = dx < 0 ? _NoticeDirection.left : _NoticeDirection.right;
      }
    } else if (_swipeAxis == _SwipeAxis.up) {
      final dy = -_panPosition.dy;
      if (dy >= 38 || (dy >= 16 && velocity.dy <= -720)) {
        direction = _NoticeDirection.up;
      }
    }
    if (direction != null) {
      unawaited(_dismiss(event, direction));
    } else {
      unawaited(_returnToRest(event));
    }
  }

  void _cancelPan(TaskCompletionFeedback event) {
    if (!_panning || !identical(_visible, event)) return;
    _panning = false;
    unawaited(_returnToRest(event));
  }

  Future<void> _returnToRest(TaskCompletionFeedback event) async {
    if (!_reducedMotion && _pose.value != _rest) {
      try {
        await _animateTo(_rest, const Duration(milliseconds: 150));
      } on TickerCanceled {
        return;
      }
    }
    if (mounted && identical(_visible, event)) _armTimer();
  }

  Future<void> _undo(TaskCompletionFeedback event) async {
    if (_isUndoing || _exiting || !identical(_visible, event)) return;
    _timer?.cancel();
    setState(() => _isUndoing = true);
    final undone = await ref
        .read(tasksControllerProvider.notifier)
        .undoCompletion(event.receipt);
    if (!mounted || !identical(_visible, event)) return;
    if (undone) {
      await _dismiss(event);
      return;
    }
    setState(() {
      _isUndoing = false;
      _undoUnavailable = true;
    });
    _armTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _entranceCurve.dispose();
    _entrance.dispose();
    _move.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(taskCompletionFeedbackProvider, (_, event) => _present(event));
    final event = _visible;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (event != null)
          Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              bottom: false,
              minimum: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SlideTransition(
                  position: _slide,
                  child: FadeTransition(
                    opacity: _entranceCurve,
                    child: ValueListenableBuilder<_Pose>(
                      valueListenable: _pose,
                      builder: (_, pose, child) => Transform.translate(
                        offset: pose.shift,
                        child: Opacity(opacity: pose.opacity, child: child),
                      ),
                      child: ExcludeSemantics(
                        excluding: _exiting,
                        child: AbsorbPointer(
                          absorbing: _exiting,
                          child: Listener(
                            onPointerDown: _fingerDown,
                            onPointerUp: _fingerUp,
                            onPointerCancel: _fingerUp,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onPanStart: _isUndoing
                                  ? null
                                  : (_) => _startPan(event),
                              onPanUpdate: _isUndoing
                                  ? null
                                  : (details) => _panBy(details.delta),
                              onPanEnd: _isUndoing
                                  ? null
                                  : (details) => _finishPan(
                                      event,
                                      details.velocity.pixelsPerSecond,
                                    ),
                              onPanCancel: _isUndoing
                                  ? null
                                  : () => _cancelPan(event),
                              child: RepaintBoundary(
                                key: _receiptBox,
                                child: _buildNotice(context, event),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildNotice(BuildContext context, TaskCompletionFeedback event) {
    final raw = event.summary;
    final summary =
        raw?.dayKey == null ||
            raw?.dayKey == event.receipt.completed.completedDay
        ? raw
        : null;
    final title = _undoUnavailable
        ? 'Отметка уже изменилась.'
        : summary?.totalPercent != null
        ? _beyond[_phraseIndex % _beyond.length]
        : summary?.planClosed == true
        ? 'План дня закрыт.'
        : _confirmed[_phraseIndex % _confirmed.length];
    final plan = summary != null && summary.planned > 0
        ? '${summary.completed} из ${summary.planned} по плану'
        : null;
    final extra = summary != null && summary.extraCompleted > 0
        ? '+${summary.extraCompleted} вне плана'
        : null;
    final total = summary?.totalPercent;
    final details = [
      if (!_undoUnavailable && plan != null && total == null) plan,
      if (!_undoUnavailable && extra != null) extra,
      if (!_undoUnavailable && total != null) '$total% всего',
    ].join(' · ');
    final theme = Theme.of(context);
    final tokens = AppColors.tokens(context);
    final accent = _undoUnavailable ? tokens.subdued : tokens.primary;
    final surface = Color.alphaBlend(
      accent.withValues(alpha: .035),
      tokens.elevatedSurface,
    );
    final border = Color.alphaBlend(accent.withValues(alpha: .18), tokens.line);
    final copy = Semantics(
      liveRegion: true,
      container: true,
      label: [
        if (!_undoUnavailable) 'Задача выполнена.',
        title,
        if (details.isNotEmpty) details.replaceAll(' · ', ', '),
      ].join(' '),
      onDismiss: _isUndoing ? null : () => _dismiss(event),
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: tokens.foreground,
                fontWeight: FontWeight.w600,
                fontSize: 15,
                height: 1.22,
              ),
            ),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                details,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.subdued,
                  height: 1.25,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    final undo = Semantics(
      label: 'Отменить выполнение',
      child: TextButton(
        onPressed: _isUndoing ? null : () => _undo(event),
        style: TextButton.styleFrom(
          foregroundColor: tokens.primary,
          disabledForegroundColor: tokens.subdued,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          textStyle: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        child: ExcludeSemantics(
          child: Text(_isUndoing ? 'Отменяем…' : 'Отменить'),
        ),
      ),
    );
    return Material(
      key: const ValueKey('completion-receipt'),
      color: surface,
      surfaceTintColor: Colors.transparent,
      shape: QDoneShape.adapt(
        context,
        monochrome: BeveledRectangleBorder(
          borderRadius: const BorderRadius.only(topRight: Radius.circular(11)),
          side: BorderSide(color: border),
        ),
        radius: 17,
        cut: 20,
      ),
      elevation: 5,
      shadowColor: tokens.shadow.withValues(alpha: tokens.isLight ? .23 : .54),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 6, 8, 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackAction =
                constraints.maxWidth < 272 ||
                MediaQuery.textScalerOf(context).scale(14) > 18;
            final main = Row(
              children: [
                ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: QDoneShape.surface(
                      context,
                      BoxDecoration(
                        color: accent.withValues(alpha: .095),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: accent.withValues(alpha: .20),
                        ),
                      ),
                      radius: 10,
                      cut: 11,
                    ),
                    child: SizedBox.square(
                      dimension: 34,
                      child: Center(
                        child: _undoUnavailable
                            ? Icon(
                                Icons.info_outline_rounded,
                                color: accent,
                                size: 18,
                              )
                            : SizedBox.square(
                                dimension: 18,
                                child: CustomPaint(
                                  key: const ValueKey(
                                    'completion-check-stroke',
                                  ),
                                  painter: _CompletionStampPainter(
                                    _entrance,
                                    accent,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: copy,
                  ),
                ),
              ],
            );
            if (_undoUnavailable) return main;
            if (stackAction) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  main,
                  Align(alignment: AlignmentDirectional.centerEnd, child: undo),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: main),
                const SizedBox(width: 7),
                undo,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The pen follows the two legs of the check once with the entrance.
class _CompletionStampPainter extends CustomPainter {
  _CompletionStampPainter(this.progress, this.ink) : super(repaint: progress);
  final Animation<double> progress;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final fraction = const Interval(
      .15,
      .95,
      curve: Curves.easeOutCubic,
    ).transform(progress.value);
    if (fraction <= 0) return;
    final path = Path()
      ..moveTo(size.width * .19, size.height * .52)
      ..lineTo(size.width * .40, size.height * .71)
      ..lineTo(size.width * .82, size.height * .29);
    final line = path.computeMetrics().single;
    canvas.drawPath(
      line.extractPath(0, line.length * fraction),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CompletionStampPainter old) =>
      ink != old.ink || progress != old.progress;
}
