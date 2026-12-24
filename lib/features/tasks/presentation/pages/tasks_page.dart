import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../widgets/task_time_picker.dart';
import 'package:qdone/features/onboarding/presentation/tour_invitation.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:flutter/rendering.dart' show HitTestResult;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_pulse_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_glyph.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_section.dart';

class TasksPage extends ConsumerWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasksState = ref.watch(tasksControllerProvider);
    final strings = QDoneLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: tasksState.when(
        loading: () =>
            const SafeArea(bottom: false, child: _TasksLoadingState()),
        error: (error, stackTrace) => _ErrorState(
          error: error,
          onRetry: () => ref.read(tasksControllerProvider.notifier).load(),
        ),
        data: (feed) {
          final controller = ref.read(tasksControllerProvider.notifier);
          final topInset = MediaQuery.paddingOf(context).top;
          final headerHeight =
              topInset +
              math.max(
                74.0,
                MediaQuery.textScalerOf(context).scale(28) * 1.25 + 12,
              );
          // Scaffold.extendBody exposes the *actual* dock and gesture-strip
          // height via MediaQuery. Paint behind the wave but never lose a row.
          final tail = MediaQuery.paddingOf(context).bottom + 16;
          return RefreshIndicator(
            edgeOffset: headerHeight,
            onRefresh: controller.load,
            child: CustomScrollView(
              key: const PageStorageKey<String>('tasks-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _HomeMasthead(
                    height: headerHeight,
                    topInset: topInset,
                    child: _Header(
                      onAdd: () => TaskFormModal.show(context, ref),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(18, 8, 18, tail),
                  sliver: SliverMainAxisGroup(
                    slivers: <Widget>[
                      const SliverToBoxAdapter(child: QDoneTourInvitation()),
                      SliverToBoxAdapter(
                        child: KeyedSubtree(
                          key: TourTarget.plan.key,
                          child: DailyPulseCard(summary: feed.dailySummary),
                        ),
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.overdue,
                        feed: feed,
                        title: strings.text('overdue'),
                        icon: TaskGlyph.overdue,
                        accent: AppColors.warningFor(context),
                        initiallyExpanded: true,
                        snoozeDuration: const Duration(minutes: 15),
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.current,
                        feed: feed,
                        title: strings.text('current'),
                        icon: TaskGlyph.current,
                        accent: AppColors.primaryFor(context),
                        initiallyExpanded: true,
                        snoozeDuration: const Duration(hours: 1),
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.future,
                        feed: feed,
                        title: strings.text('future'),
                        icon: TaskGlyph.upcoming,
                        accent: AppColors.secondaryFor(context),
                        initiallyExpanded: false,
                        snoozeDuration: const Duration(hours: 1),
                      ),
                      _gap(14),
                      _section(
                        context,
                        ref,
                        kind: TaskSectionKind.completed,
                        feed: feed,
                        title: strings.text('completed'),
                        icon: TaskGlyph.archive,
                        accent: AppColors.subdued(context),
                        initiallyExpanded: false,
                        snoozeDuration: const Duration(hours: 1),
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

  Widget _section(
    BuildContext context,
    WidgetRef ref, {
    required TaskSectionKind kind,
    required TasksFeedState feed,
    required String title,
    required TaskGlyph icon,
    required Color accent,
    required bool initiallyExpanded,
    required Duration snoozeDuration,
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
      onDelete: controller.archive,
      onSnooze: (task) => controller.snooze(task, snoozeDuration),
      onReschedule: (task) => _rescheduleTask(context, ref, task: task),
      onEdit: (task) => TaskFormModal.show(context, ref, task: task),
      onSubtaskChange: controller.setSubtaskDone,
    );
  }
}

SliverToBoxAdapter _gap(double height) {
  return SliverToBoxAdapter(child: SizedBox(height: height));
}

/// Pin the controls, not the list. Only this narrow strip samples the
/// backdrop, and only after content actually passes beneath the masthead.
class _HomeMasthead extends SliverPersistentHeaderDelegate {
  const _HomeMasthead({
    required this.height,
    required this.topInset,
    required this.child,
  });
  final double height, topInset;
  final Widget child;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  bool shouldRebuild(_HomeMasthead old) =>
      height != old.height || topInset != old.topInset || child != old.child;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final frosted = overlapsContent || shrinkOffset > .5;
    final canvas = AppColors.tokens(context).canvas;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        if (frosted)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            // Extend only the paint, not the sliver or its hit target. The
            // fade starts below the text instead of revealing two competing
            // labels at the pinned title's baseline.
            bottom: -36,
            child: IgnorePointer(
              key: const ValueKey('home-masthead-frost'),
              child: QDoneFeatheredGlass(
                key: const ValueKey('home-masthead-feather'),
                edge: AxisDirection.down,
                feather: 52,
                tint: canvas.withValues(alpha: .84),
              ),
            ),
          ),
        Padding(
          key: const ValueKey('home-pinned-header'),
          padding: EdgeInsets.fromLTRB(18, topInset + 4, 18, 4),
          child: Align(alignment: Alignment.center, child: child),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({this.onAdd});

  final Future<void> Function()? onAdd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      KeyedSubtree(
        key: TourTarget.burger.key,
        child: const QDoneSidebarButton(),
      ),
      Expanded(
        // Measure the actual free width after the optional menu control.
        // Narrow screens keep the complete wordmark and an accessible CTA.
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              const Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: QDoneBrandText(fontSize: 28, letterSpacing: 4.8),
                ),
              ),
              const SizedBox(width: 8),
              KeyedSubtree(
                key: TourTarget.add.key,
                child: context.isClassicQDone
                    ? _ClassicAddTaskButton(onAdd: onAdd)
                    : _AddTaskButton(
                        onAdd: onAdd,
                        showLabel:
                            constraints.maxWidth >= 282 &&
                            MediaQuery.textScalerOf(context).scale(14) <= 18,
                      ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

// 0.5.12 used one 48dp NeonActionButton with the literal plus, the
// repeating interior sweep and the glow on its lower rim. Reuse that
// exact control rather than painting the modern inlaid key into a pill.
class _ClassicAddTaskButton extends StatefulWidget {
  const _ClassicAddTaskButton({required this.onAdd});
  final Future<void> Function()? onAdd;

  @override
  State<_ClassicAddTaskButton> createState() => _ClassicAddTaskButtonState();
}

class _ClassicAddTaskButtonState extends State<_ClassicAddTaskButton> {
  bool _opening = false;

  Future<void> _open() async {
    final action = widget.onAdd;
    if (_opening || action == null) return;
    setState(() => _opening = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Создать задачу',
    excludeFromSemantics: true,
    child: RepaintBoundary(
      child: NeonActionButton(
        key: const ValueKey('home-classic-add'),
        onPressed: widget.onAdd == null ? null : _open,
        height: 48,
        attentionGlow: !_opening,
        label: const Text(
          '+',
          semanticsLabel: 'Создать задачу',
          style: TextStyle(fontSize: 22, height: 1),
        ),
      ),
    ),
  );
}

// Persist the quiet interval across tab changes or reconstruction of the home
// list. A press never disables future invitations for the rest of the session.
final _addInvitationSession = Provider<_AddInvitationSession>(
  (_) => _AddInvitationSession(),
);

class _AddInvitationSession {
  bool hasPlayedOrInteracted = false;
}

class _AddTaskButton extends ConsumerStatefulWidget {
  const _AddTaskButton({required this.onAdd, required this.showLabel});

  final Future<void> Function()? onAdd;
  final bool showLabel;

  @override
  ConsumerState<_AddTaskButton> createState() => _AddTaskButtonState();
}

class _AddTaskButtonState extends ConsumerState<_AddTaskButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _radius = BorderRadius.all(Radius.circular(19));
  static const _label = 'Создать задачу';
  final _hitTarget = GlobalKey();
  late final _cue = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 880),
  );
  Timer? _cueTimer;
  bool _sheetOpen = false;
  bool _pointerDown = false;
  bool _routeActive = false;
  bool _mediaDisablesMotion = false;

  bool get _reduceMotion =>
      _mediaDisablesMotion ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .reduceMotion;

  bool get _canInvite {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        _routeActive &&
        widget.onAdd != null &&
        !_sheetOpen &&
        !_pointerDown &&
        !_reduceMotion &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cue.addStatusListener(_onCueStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaDisablesMotion = MediaQuery.disableAnimationsOf(context);
    _routeActive =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    _syncCue();
  }

  @override
  void didUpdateWidget(covariant _AddTaskButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.onAdd == null) != (widget.onAdd == null)) _syncCue();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncCue();

  @override
  void didChangeAccessibilityFeatures() {
    // iOS reports reduceMotion separately from MediaQuery.disableAnimations.
    setState(() {});
    _syncCue();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cueTimer?.cancel();
    _cue.removeStatusListener(_onCueStatus);
    _cue.dispose();
    super.dispose();
  }

  void _syncCue() {
    if (!_canInvite) {
      _stopCue();
      return;
    }
    if (_cueTimer != null || _cue.isAnimating) return;
    final session = ref.read(_addInvitationSession);
    _schedule(
      session.hasPlayedOrInteracted
          ? const Duration(seconds: 6)
          : const Duration(milliseconds: 220),
      warmedUp: session.hasPlayedOrInteracted,
    );
  }

  void _onCueStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _syncCue();
  }

  void _schedule(Duration delay, {required bool warmedUp}) {
    _cueTimer = Timer(delay, () {
      _cueTimer = null;
      if (!_canInvite) return;
      if (!_isHittable()) {
        // The first-run splash and transient barriers may cover the button
        // without changing the branch's route. No animation under a barrier.
        _schedule(const Duration(milliseconds: 650), warmedUp: false);
        return;
      }
      if (!warmedUp) {
        _schedule(const Duration(seconds: 1), warmedUp: true);
        return;
      }
      ref.read(_addInvitationSession).hasPlayedOrInteracted = true;
      _cue.forward(from: 0);
    });
  }

  bool _isHittable() {
    final target = _hitTarget.currentContext?.findRenderObject();
    if (target is! RenderBox || !target.attached || !target.hasSize) {
      return false;
    }
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      target.localToGlobal(target.size.center(Offset.zero)),
      View.of(context).viewId,
    );
    return result.path.any((entry) => identical(entry.target, target));
  }

  void _stopCue() {
    _cueTimer?.cancel();
    _cueTimer = null;
    if (_cue.isAnimating) _cue.reset();
  }

  void _suspendForPress() {
    _pointerDown = true;
    ref.read(_addInvitationSession).hasPlayedOrInteracted = true;
    _stopCue();
  }

  void _releasePress() {
    _pointerDown = false;
    _syncCue();
  }

  Future<void> _addTask() async {
    final open = widget.onAdd;
    if (open == null || _sheetOpen) return;
    // Guard even taps in the same frame, before the sheet's barrier can hit-test.
    _sheetOpen = true;
    ref.read(_addInvitationSession).hasPlayedOrInteracted = true;
    _stopCue();
    try {
      await open();
    } finally {
      _sheetOpen = false;
      if (mounted) _syncCue();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.tokens(context);
    final reduceMotion = _reduceMotion;
    final enabled = widget.onAdd != null;
    final sign = tokens.isLight ? const Color(0xFF202022) : tokens.canvas;
    final caption = enabled
        ? (tokens.isLight ? const Color(0xFFFBFAF7) : tokens.foreground)
        : tokens.subdued;
    final shape = widget.showLabel ? const Size(148, 62) : const Size(66, 58);
    final cue = reduceMotion || !enabled ? kAlwaysDismissedAnimation : _cue;
    final well = enabled
        ? (tokens.isLight ? const Color(0xFFF4F1EA) : tokens.primary)
        : tokens.mutedSurface;
    return Listener(
      key: _hitTarget,
      onPointerDown: enabled ? (_) => _suspendForPress() : null,
      onPointerUp: enabled ? (_) => _releasePress() : null,
      onPointerCancel: enabled ? (_) => _releasePress() : null,
      child: Tooltip(
        message: _label,
        excludeFromSemantics: true,
        child: FilledButton(
          onPressed: enabled ? _addTask : null,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(shape),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            animationDuration: Duration.zero,
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            shape: const WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: _radius),
            ),
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            backgroundBuilder: (context, states, child) {
              final disabled = states.contains(WidgetState.disabled);
              final pressed = !disabled && states.contains(WidgetState.pressed);
              final focused = !disabled && states.contains(WidgetState.focused);
              final hovered = !disabled && states.contains(WidgetState.hovered);
              final feedback = pressed
                  ? .10
                  : hovered
                  ? .055
                  : 0.0;
              final fill = tokens.isLight
                  ? const Color(0xFF343436)
                  : Color.alphaBlend(
                      tokens.primary.withValues(alpha: .23),
                      tokens.elevatedSurface,
                    );
              final lowerFill = tokens.isLight
                  ? const Color(0xFF171719)
                  : tokens.canvas;
              return TweenAnimationBuilder<double>(
                tween: Tween<double>(end: pressed && !reduceMotion ? 0.96 : 1),
                duration: reduceMotion
                    ? Duration.zero
                    : Duration(milliseconds: pressed ? 80 : 130),
                curve: Curves.easeOutCubic,
                builder: (context, scale, surface) => Transform.scale(
                  scale: scale,
                  transformHitTests: false,
                  child: surface,
                ),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _AddKeyPlate(
                      cue,
                      hasCaption: widget.showLabel,
                      useSharedShape: !tokens.isLight,
                      top: disabled
                          ? tokens.mutedSurface
                          : Color.alphaBlend(
                              caption.withValues(alpha: feedback),
                              fill,
                            ),
                      bottom: disabled
                          ? tokens.surface
                          : Color.alphaBlend(
                              caption.withValues(alpha: feedback),
                              lowerFill,
                            ),
                      rim: disabled
                          ? tokens.line
                          : tokens.isLight
                          ? const Color(0xFF737373)
                          : tokens.primary.withValues(alpha: .74),
                      well: well,
                      focus: focused ? tokens.foreground : null,
                    ),
                    child: child,
                  ),
                ),
              );
            },
          ),
          child: Semantics(
            label: _label,
            excludeSemantics: true,
            child: SizedBox.fromSize(
              size: shape,
              child: widget.showLabel
                  ? Padding(
                      padding: const EdgeInsets.only(left: 9, right: 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 43,
                            height: 42,
                            child: CustomPaint(
                              key: const ValueKey('add-task-cut-sign'),
                              painter: _AddCutSign(
                                cue,
                                enabled ? sign : tokens.subdued,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Новая',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: caption.withValues(alpha: .83),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    height: 1.04,
                                    letterSpacing: .45,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Задача',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: caption,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.04,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : Center(
                      child: SizedBox(
                        width: 43,
                        height: 42,
                        child: CustomPaint(
                          key: const ValueKey('add-task-cut-sign'),
                          painter: _AddCutSign(
                            cue,
                            enabled ? sign : tokens.subdued,
                          ),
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

/// The chamfer echos the brand's angled Q tail without adding another logo.
/// The right-hand label remains on a quiet, high-contrast field throughout.
class _AddKeyPlate extends CustomPainter {
  _AddKeyPlate(
    this.progress, {
    required this.hasCaption,
    required this.useSharedShape,
    required this.top,
    required this.bottom,
    required this.rim,
    required this.well,
    this.focus,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final bool hasCaption;
  final bool useSharedShape;
  final Color top, bottom, rim, well;
  final Color? focus;

  Path _plate(Size s) {
    const o = 1.2;
    final w = s.width - o, h = s.height - o;
    return Path()
      ..moveTo(18, o)
      ..lineTo(w - 20, o)
      ..quadraticBezierTo(w - 16, o, w - 13, 4.0)
      ..lineTo(w - 3.5, 13.4)
      ..quadraticBezierTo(w, 17, w, 21)
      ..lineTo(w, h - 17)
      ..quadraticBezierTo(w, h, w - 17, h)
      ..lineTo(18, h)
      ..quadraticBezierTo(o, h, o, h - 17)
      ..lineTo(o, 18)
      ..quadraticBezierTo(o, o, 18, o)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outline = useSharedShape
        ? QDoneShape.path(rect.deflate(1.2), radius: 17, cut: 20)
        : _plate(size);
    final paint = Paint();
    paint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [top, bottom],
    ).createShader(rect);
    canvas.drawPath(outline, paint);
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = focus == null ? 1.6 : 2.2
      ..color = focus ?? rim;
    canvas.drawPath(outline, paint);
    final wellRect = Rect.fromLTWH(
      hasCaption ? 9 : (size.width - 43) / 2,
      (size.height - 42) / 2,
      43,
      42,
    );
    final wellShape = RRect.fromRectAndRadius(
      wellRect,
      const Radius.circular(11),
    );
    paint
      ..style = PaintingStyle.fill
      ..color = well;
    canvas.drawRRect(wellShape, paint);
    // Fine lip below the separate physical-looking key, not an outer glow.
    paint
      ..color = const Color(0x1C000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        wellRect.deflate(.6),
        const Radius.circular(10.4),
      ),
      paint,
    );
    if (hasCaption) {
      paint
        ..color = rim.withValues(alpha: .45)
        ..strokeWidth = .85;
      canvas.drawLine(
        Offset(wellRect.right + 5.9, 17),
        Offset(wellRect.right + 5.9, size.height - 17),
        paint,
      );
    }

    final t = progress.value;
    if (t <= 0 || t >= 1) return;
    final accent = math.sin(math.pi * t);
    final center = wellRect.center;
    final keyInner = RRect.fromRectAndRadius(
      wellRect.deflate(2.4),
      const Radius.circular(8),
    );
    final x = center.dx - 27 + 54 * Curves.easeInOutCubic.transform(t);
    canvas.save();
    canvas.clipRRect(keyInner);
    final a = Offset(x - 10, wellRect.bottom);
    final b = Offset(x + 13, wellRect.top);
    paint
      ..color = Colors.white.withValues(alpha: .46 * accent)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(a, b, paint);
    canvas.restore();
    // The light exits the key through the upper shoulder and rounds the cut.
    // Both elements share one short controller; nothing repaints in idle.
    final rail = Path()
      ..moveTo(wellRect.left + 4, wellRect.top + 7)
      ..quadraticBezierTo(
        wellRect.left + 4,
        4,
        hasCaption ? wellRect.right + 9 : size.width - 24,
        4,
      )
      ..lineTo(size.width - 22, 4)
      ..quadraticBezierTo(size.width - 18, 4, size.width - 14, 8)
      ..lineTo(size.width - 7, 15)
      ..quadraticBezierTo(size.width - 4, 19, size.width - 4, 23);
    final metric = rail.computeMetrics().single;
    final head = metric.length * Curves.easeInOutCubic.transform(t);
    final trail = math.min(29.0, metric.length * .36);
    paint
      ..color = Colors.white.withValues(alpha: .94 * accent)
      ..strokeWidth = 2.6;
    canvas.drawPath(metric.extractPath(math.max(0, head - trail), head), paint);
  }

  @override
  bool shouldRepaint(_AddKeyPlate old) =>
      old.progress != progress ||
      old.hasCaption != hasCaption ||
      old.useSharedShape != useSharedShape ||
      old.top != top ||
      old.bottom != bottom ||
      old.rim != rim ||
      old.well != well ||
      old.focus != focus;
}

/// Draw the plus as a chisel-cut sign, then spread its arms with the light cue.
class _AddCutSign extends CustomPainter {
  _AddCutSign(this.progress, this.ink) : super(repaint: progress);
  final Animation<double> progress;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final phase = const Interval(
      .04,
      .68,
      curve: Curves.easeInOut,
    ).transform(progress.value);
    final flutter = math.sin(math.pi * phase);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(.16 * flutter);
    canvas.translate(-c.dx, -c.dy);
    final arm = 9.6 + 3.8 * flutter;
    const t = 1.6;
    const bevel = 1.7;
    final c1 = c.dx, c2 = c.dy;
    final plus = Path()
      ..moveTo(c1 - t, c2 - arm + bevel)
      ..lineTo(c1 - t + bevel, c2 - arm)
      ..lineTo(c1 + t, c2 - arm)
      ..lineTo(c1 + t, c2 - t)
      ..lineTo(c1 + arm, c2 - t)
      ..lineTo(c1 + arm, c2 + t - bevel)
      ..lineTo(c1 + arm - bevel, c2 + t)
      ..lineTo(c1 + t, c2 + t)
      ..lineTo(c1 + t, c2 + arm)
      ..lineTo(c1 - t + bevel, c2 + arm)
      ..lineTo(c1 - t, c2 + arm - bevel)
      ..lineTo(c1 - t, c2 + t)
      ..lineTo(c1 - arm, c2 + t)
      ..lineTo(c1 - arm, c2 - t + bevel)
      ..lineTo(c1 - arm + bevel, c2 - t)
      ..lineTo(c1 - t, c2 - t)
      ..close();
    canvas.drawPath(plus, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AddCutSign old) =>
      old.progress != progress || old.ink != ink;
}

class _TasksLoadingState extends StatelessWidget {
  const _TasksLoadingState();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 112),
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

Future<void> _rescheduleTask(
  BuildContext context,
  WidgetRef ref, {
  required Task task,
}) async {
  final date = await showDatePicker(
    context: context,
    useRootNavigator: true,
    initialDate: task.dueDate,
    firstDate: DateTime.now().subtract(const Duration(days: 365)),
    lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
  );
  if (date == null || !context.mounted) {
    return;
  }
  final time = await showTaskTimePicker(
    context,
    task.dueTime,
    useRootNavigator: true,
  );
  if (time == null || !context.mounted) {
    return;
  }
  await ref
      .read(tasksControllerProvider.notifier)
      .reschedule(
        task,
        DateTime(date.year, date.month, date.day, time.hour, time.minute),
      );
}
