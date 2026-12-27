import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';

/// The app stays mounted exactly once, including its Navigator and real form.
/// Routes (including cold deep links) are untouched until the user starts.
class QDoneTourHost extends ConsumerStatefulWidget {
  const QDoneTourHost({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;
  @override
  ConsumerState<QDoneTourHost> createState() => _Host();
}

class _Host extends ConsumerState<QDoneTourHost> with WidgetsBindingObserver {
  final surface = GlobalKey();
  int revision = 0;
  bool pending = false, owningForm = false, editing = false, located = false;
  ModalRoute<dynamic>? form;
  Rect? rect;
  String? expectedPath;
  static final _blur = ImageFilter.blur(sigmaX: 2.6, sigmaY: 2.6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.router.routerDelegate.addListener(_routeChanged);
  }

  @override
  void dispose() {
    revision++;
    widget.router.routerDelegate.removeListener(_routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  TourStop? get step => ref.read(liveTourProvider);
  bool _ok(int id) => mounted && id == revision;
  @override
  void didChangeMetrics() {
    if (step != null) _reposition();
  }

  void _after(VoidCallback fn) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) fn();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _routeChanged() {
    // Don't override incoming widget/deep links or Android navigation. User
    // actions outside the tour win; never outline an offstage page.
    final expected = expectedPath;
    if (expected == null || step == null) return;
    if (widget.router.routerDelegate.currentConfiguration.uri.path !=
        expected) {
      _after(() {
        if (step != null &&
            expectedPath == expected &&
            widget.router.routerDelegate.currentConfiguration.uri.path !=
                expected) {
          _stop();
        }
      });
    }
  }

  void _stop() => ref.read(liveTourProvider.notifier).state = null;
  void _next() {
    final s = step;
    if (s == null) return;
    ref.read(liveTourProvider.notifier).state = s == TourStop.values.last
        ? null
        : TourStop.values[s.index + 1];
  }

  bool _closeOwnedSheet() {
    if (!owningForm) return true;
    owningForm = false;
    final sheet = form;
    form = null;
    final field = TourTarget.name.key.currentWidget;
    if (!editing &&
        field is TextField &&
        field.controller?.text.isNotEmpty == true) {
      // Also preserve an OS autofill/accessibility edit made during a route transition.
      return false;
    }
    if (!editing && sheet != null && sheet.isActive && sheet.isCurrent) {
      // Only our blank guide sheet; never pop an unrelated page/dialog.
      sheet.navigator!.pop();
    }
    return true;
  }

  void _changed(TourStop? old, TourStop? s) {
    final id = ++revision;
    pending = false;
    located = false;
    expectedPath = s?.path;
    if (mounted) setState(() => rect = null);
    _after(() {
      if (!_ok(id)) return;
      if (old == TourStop.name || (s != TourStop.name && owningForm)) {
        if (!_closeOwnedSheet()) {
          if (s != null) _stop();
          return;
        }
      }
      editing = false;
      if (s == null) return;
      if (widget.router.routerDelegate.currentConfiguration.uri.path !=
          s.path) {
        widget.router.go(s.path);
      }
      _seek(id, s, 0, false);
    });
  }

  TourTarget _anchor(TourStop s) {
    if (s == TourStop.navigation &&
        ref.read(settingsControllerProvider).valueOrNull?.dockStyle ==
            DockStyle.sidebar) {
      return TourTarget.burger;
    }
    return s.target;
  }

  void _seek(int id, TourStop s, int attempt, bool revealed) {
    if (!_ok(id) || step != s) return;
    _after(() {
      if (!_ok(id) || step != s) return;
      final onPage =
          widget.router.routerDelegate.currentConfiguration.uri.path == s.path;
      if (s == TourStop.name && !owningForm && onPage) {
        final home = TourTarget.add.key.currentContext;
        if (home != null &&
            home.mounted &&
            ModalRoute.of(home)?.isCurrent == true) {
          owningForm = true;
          unawaited(
            TaskFormModal.show(
              home,
              ref,
              guideTitle: true,
              onGuideRoute: (r) {
                form = r;
              },
            ).whenComplete(() {
              if (!mounted) return;
              if (owningForm && step == TourStop.name) {
                owningForm = false;
                form = null;
                // Android/user closed the actual form. Return to the visible +.
                ref.read(liveTourProvider.notifier).state = TourStop.add;
              }
            }),
          );
        }
      }
      final c = _anchor(s).key.currentContext;
      final b = c?.findRenderObject();
      final host = surface.currentContext?.findRenderObject();
      final route = c == null ? null : ModalRoute.of(c);
      if (onPage &&
          c != null &&
          c.mounted &&
          b is RenderBox &&
          b.attached &&
          b.hasSize &&
          b.size.shortestSide > 1 &&
          host is RenderBox &&
          host.hasSize &&
          route?.isCurrent != false) {
        if (!revealed && s != TourStop.add && s != TourStop.navigation) {
          // A real scroll, including lazy/nested settings, never fake coordinates.
          unawaited(
            Scrollable.ensureVisible(
              c,
              alignment: .33,
              duration: Duration.zero,
            ),
          );
          _seek(id, s, attempt + 1, true);
          return;
        }
        final anim = route?.animation;
        if ((anim?.status != AnimationStatus.forward &&
                anim?.status != AnimationStatus.reverse) ||
            attempt >= 55) {
          final full = MatrixUtils.transformRect(
            b.getTransformTo(host),
            Offset.zero & b.size,
          );
          final pad = MediaQuery.viewPaddingOf(context);
          final bounds = Rect.fromLTRB(
            2,
            pad.top + 1,
            host.size.width - 2,
            host.size.height - pad.bottom - 1,
          );
          final r = full.inflate(4).intersect(bounds);
          if (r.isFinite &&
              r.width >= 14 &&
              r.height >= 14 &&
              (r.width * r.height) >= (full.width * full.height) * .68) {
            located = true;
            if (rect != r) setState(() => rect = r);
            return;
          }
        }
      }
      if (attempt == 2 && s == TourStop.plan) {
        final key = TourTarget.add.key.currentContext;
        final sc = key == null ? null : Scrollable.maybeOf(key);
        if (sc != null && sc.position.hasContentDimensions) {
          sc.position.jumpTo(sc.position.minScrollExtent);
        }
      }
      if (attempt == 4 && s == TourStop.navStyle && c == null) {
        final key = TourTarget.palette.key.currentContext;
        final sc = key == null ? null : Scrollable.maybeOf(key);
        if (sc != null && sc.position.hasContentDimensions) {
          sc.position.jumpTo(
            math.min(
              sc.position.maxScrollExtent,
              sc.position.pixels + sc.position.viewportDimension * .66,
            ),
          );
        }
      }
      if (attempt >= 65) {
        // Unavailable platform feature or changed route: a clear hole is
        // never guessed. Controls still allow advancing, backing up or exit.
        if (rect != null || !located) {
          setState(() {
            rect = null;
            located = true;
          });
        }
        return;
      }
      _seek(id, s, attempt + 1, revealed);
    });
  }

  void _reposition() {
    if (pending) return;
    pending = true;
    final id = revision;
    _after(() {
      if (!_ok(id)) return;
      pending = false;
      final s = step;
      if (s != null) _seek(id, s, 0, true);
    });
  }

  void _targetTap(TourStop s) {
    if (s == TourStop.name) {
      // Giving the user a live editor ends the guide first. Consequently
      // Next/Back can only ever close our untouched demonstration form.
      final field = TourTarget.name.key.currentWidget;
      editing = true;
      _stop();
      _after(() {
        if (field is TextField) field.focusNode?.requestFocus();
      });
    } else if (s.live) {
      final target = _anchor(s).key.currentContext;
      _stop();
      _after(() {
        if (target == null || !target.mounted) return;
        for (final node
            in FocusManager.instance.rootScope.traversalDescendants) {
          final c = node.context;
          if (c == null || !node.canRequestFocus) continue;
          bool matches = identical(c, target);
          c.visitAncestorElements((e) {
            if (identical(e, target)) {
              matches = true;
              return false;
            }
            return true;
          });
          if (matches) {
            node.requestFocus();
            return;
          }
        }
      });
    } else {
      _next();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(liveTourProvider);
    ref.listen<TourStop?>(liveTourProvider, (a, b) => _changed(a, b));
    if (s != null) {
      ref.listen(
        settingsControllerProvider.select(
          (v) => (
            v.valueOrNull?.themeMode,
            v.valueOrNull?.dockStyle,
            v.valueOrNull?.interfaceStyle,
          ),
        ),
        (_, _) => _reposition(),
      );
    }
    final high = MediaQuery.highContrastOf(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final child = ExcludeFocus(
      excluding: s != null,
      child: ExcludeSemantics(
        excluding: s != null,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (s != null && n.metrics.axis == Axis.vertical && rect != null) {
              _reposition();
            }
            return false;
          },
          child: widget.child,
        ),
      ),
    );
    return Stack(
      key: surface,
      fit: StackFit.expand,
      children: [
        child,
        if (s != null)
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: _CoachLayer(
                step: s,
                rect: rect,
                pending: !located,
                blur: high || still ? null : _blur,
                onNext: _next,
                onBack: () => backInTour(ref),
                onSkip: _stop,
                onTarget: () => _targetTap(s),
              ),
            ),
          ),
      ],
    );
  }
}

class _CoachLayer extends StatelessWidget {
  const _CoachLayer({
    required this.step,
    required this.rect,
    required this.pending,
    required this.blur,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
    required this.onTarget,
  });
  final TourStop step;
  final Rect? rect;
  final bool pending;
  final ImageFilter? blur;
  final VoidCallback onNext, onBack, onSkip, onTarget;
  @override
  Widget build(BuildContext context) {
    final r = rect;
    final cut = _Cutout(r);
    final c = AppColors.tokens(context);
    final shade = ColoredBox(
      color: Colors.black.withValues(
        alpha: MediaQuery.highContrastOf(context) ? .82 : .48,
      ),
    );
    return Stack(
      key: const ValueKey('tour-live-overlay'),
      fit: StackFit.expand,
      children: [
        // This clip is also a hit-test mask. The uncovered live choices pass
        // real pointer gestures down to the actual buttons/slider, not clones.
        ClipPath(
          clipper: cut,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: blur == null
                ? shade
                : BackdropFilter(filter: blur!, child: shade),
          ),
        ),
        if (r != null) ...[
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(step),
              tween: Tween(begin: 0, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              builder: (_, phase, _) => CustomPaint(
                painter: _Outline(r.inflate((1 - phase) * 2), c.primary, phase),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: r,
            child: step.live
                ? const IgnorePointer(
                    child: SizedBox(key: ValueKey('tour-target-hole')),
                  )
                : GestureDetector(
                    key: const ValueKey('tour-target-hole'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: onTarget,
                  ),
          ),
        ],
        LayoutBuilder(
          builder: (context, b) {
            final pad = MediaQuery.viewPaddingOf(context);
            final top = pad.top + 8,
                bottom =
                    b.maxHeight -
                    math.max(
                      pad.bottom,
                      MediaQuery.viewInsetsOf(context).bottom,
                    ) -
                    8;
            final useBelow = r != null && bottom - r.bottom >= r.top - top;
            final maxH = math.max(
              76.0,
              r == null
                  ? bottom - top
                  : useBelow
                  ? bottom - r.bottom - 12
                  : r.top - top - 12,
            );
            final panel = _CoachCard(
              step: step,
              ready: r != null,
              pending: pending,
              next: onNext,
              back: onBack,
              skip: onSkip,
              onTarget: onTarget,
            );
            return Stack(
              children: [
                Positioned(
                  left: math.max(pad.left + 10, (b.maxWidth - 430) / 2),
                  right: math.max(pad.right + 10, (b.maxWidth - 430) / 2),
                  top: r != null && useBelow ? r.bottom + 10 : null,
                  bottom: r != null && !useBelow
                      ? b.maxHeight - r.top + 10
                      : r == null
                      ? b.maxHeight - bottom
                      : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxH),
                    child: panel,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Cutout extends CustomClipper<Path> {
  const _Cutout(this.rect);
  final Rect? rect;
  @override
  Path getClip(Size size) {
    final p = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (rect case final r?) {
      p.addRRect(RRect.fromRectAndRadius(r, const Radius.circular(15)));
    }
    return p;
  }

  @override
  bool shouldReclip(_Cutout old) => old.rect != rect;
}

class _Outline extends CustomPainter {
  const _Outline(this.r, this.accent, this.phase);
  final double phase;
  final Rect r;
  final Color accent;
  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(15));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = Colors.black.withValues(alpha: .62 * phase);
    canvas.drawRRect(rr, p);
    p
      ..strokeWidth = 2
      ..color = Color.lerp(accent, Colors.white, .44)!.withValues(alpha: phase);
    canvas.drawRRect(rr, p);
  }

  @override
  bool shouldRepaint(_Outline old) =>
      r != old.r || accent != old.accent || phase != old.phase;
}

class _CoachCard extends StatelessWidget {
  const _CoachCard({
    required this.step,
    required this.ready,
    required this.pending,
    required this.next,
    required this.back,
    required this.skip,
    required this.onTarget,
  });
  final TourStop step;
  final bool ready, pending;
  final VoidCallback next, back, skip, onTarget;
  @override
  Widget build(BuildContext context) {
    final c = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final compact =
        MediaQuery.textScalerOf(context).scale(14) > 20 ||
        MediaQuery.sizeOf(context).width < 340;
    final last = step == TourStop.values.last;
    final shape = QDoneShape.of(
      context,
      radius: 20,
      cut: 21,
    ).copyWith(side: BorderSide(color: c.line));
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              skip();
              return null;
            },
          ),
        },
        child: FocusTraversalGroup(
          child: Focus(
            autofocus: true,
            child: DecoratedBox(
              key: const ValueKey('tour-tooltip'),
              decoration: ShapeDecoration(
                shape: shape,
                color: c.elevatedSurface,
              ),
              child: SingleChildScrollView(
                key: ValueKey('tour-copy-${step.name}'),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.explore_outlined,
                          color: c.primary,
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Экскурсия  ·  ${step.index + 1}/${TourStop.values.length}',
                            style: type.labelLarge?.copyWith(color: c.subdued),
                          ),
                        ),
                        if (ready && (step.live || step == TourStop.name))
                          IconButton(
                            onPressed: onTarget,
                            icon: const Icon(
                              Icons.touch_app_outlined,
                              semanticLabel:
                                  'Перейти к элементу и выйти из экскурсии',
                            ),
                          ),
                        TextButton(
                          key: const ValueKey('tour-skip'),
                          onPressed: skip,
                          child: const Text('Пропустить'),
                        ),
                      ],
                    ),
                    AnimatedSwitcher(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      child: Semantics(
                        key: ValueKey(step),
                        header: true,
                        liveRegion: true,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            step.title,
                            style: type.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pending
                          ? 'Открываем нужный элемент…'
                          : !ready
                          ? 'Этот элемент сейчас недоступен. Можно перейти дальше.'
                          : step.text,
                      style: type.bodyMedium,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (step.index > 0)
                          compact
                              ? IconButton(
                                  key: const ValueKey('tour-back'),

                                  onPressed: back,
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    semanticLabel: 'Назад',
                                  ),
                                )
                              : TextButton.icon(
                                  key: const ValueKey('tour-back'),
                                  onPressed: back,
                                  icon: const Icon(Icons.arrow_back_rounded),
                                  label: const Text('Назад'),
                                ),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(56, 48),
                                backgroundColor: c.primary,
                                foregroundColor:
                                    c.primary.computeLuminance() > .179
                                    ? Colors.black
                                    : Colors.white,
                                shape: QDoneShape.of(
                                  context,
                                  radius: 14,
                                  cut: 13,
                                ),
                              ),
                              key: const ValueKey('tour-next'),
                              onPressed: next,
                              icon: Icon(
                                last
                                    ? Icons.check_rounded
                                    : Icons.arrow_forward_rounded,
                              ),
                              label: Text(last ? 'Готово' : 'Далее'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
