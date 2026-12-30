import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/app_fonts.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';
import 'package:qdone/shared/components/qdone_destinations.dart';

/// The child stays mounted between all five navigation styles. Only the small
/// translation layer listens to drawer motion; the routed page is not rebuilt.
class QDoneSidebarHost extends StatefulWidget {
  const QDoneSidebarHost({
    super.key,
    required this.enabled,
    required this.currentIndex,
    required this.onSelect,
    required this.onNewChat,
    required this.child,
  });

  final bool enabled;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onNewChat;
  final Widget child;

  @override
  State<QDoneSidebarHost> createState() => _QDoneSidebarHostState();
}

class _QDoneSidebarHostState extends State<QDoneSidebarHost>
    with SingleTickerProviderStateMixin {
  _SidePanelRoute? _route;

  late final _pull = AnimationController(
    vsync: this,
    duration: _motionTime,
    reverseDuration: const Duration(milliseconds: 150),
  );
  bool _pulling = false;
  Color get _scrim => Colors.black.withValues(
    alpha: Theme.of(context).brightness == Brightness.dark ? .32 : .18,
  );

  Future<void> _open([double from = 0]) async {
    if (!widget.enabled || _route != null) return;
    final nav = Navigator.of(context, rootNavigator: true);
    final route = _SidePanelRoute(
      index: widget.currentIndex,
      reduced: MediaQuery.disableAnimationsOf(context),
      capturedThemes: InheritedTheme.capture(from: context, to: nav.context),
      scrim: _scrim,
      from: from,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _route = route;
    final result = nav.push<int>(route);
    _pull.value = 0;
    setState(() {});
    final index = await result;
    if (mounted && widget.enabled && index != null) {
      if (index == _newChat) {
        widget.onNewChat();
      } else {
        widget.onSelect(index);
      }
    }
    await route.completed;
    if (mounted && identical(_route, route)) {
      setState(() => _route = null);
    }
  }

  /// In case an external settings update removes the drawer while it is open,
  /// remove only our route, never a dialog that might be above it.
  void _removeRoute(_SidePanelRoute? route) {
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    _route?.updateMotion(reduce);
  }

  @override
  void didUpdateWidget(QDoneSidebarHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _pulling = false;
      _pull.value = 0;
      _removeRoute(_route);
    }
  }

  @override
  void dispose() {
    _removeRoute(_route);
    _pull.dispose();
    super.dispose();
  }

  Map<Type, GestureRecognizerFactory> _openGestures(
    double width,
    bool noMotion, {
    Rect? area,
    double slopFactor = 1,
  }) => {
    _OpenSwipe: GestureRecognizerFactoryWithHandlers<_OpenSwipe>(
      _OpenSwipe.new,
      (g) {
        g.area = area;
        g.slopFactor = slopFactor;
        g.onDistance = (distance) {
          if (_route != null || !widget.enabled) return;
          _pulling = true;
          _pull.value = (distance / width).clamp(0, 1);
        };
        g.onEnd = (velocity, cancelled) {
          if (!_pulling) return;
          _pulling = false;
          final v = _pull.value;
          if (!cancelled &&
              (velocity > 470 || (velocity >= -470 && v >= .32))) {
            _open(noMotion ? 0 : v);
          } else if (noMotion) {
            _pull.value = 0;
          } else {
            _pull.reverse();
          }
        };
      },
    ),
  };

  @override
  Widget build(BuildContext context) {
    final noMotion = MediaQuery.disableAnimationsOf(context);
    return _DrawerScope(
      open: widget.enabled ? _open : null,
      opened: _route != null,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final insets = MediaQuery.viewPaddingOf(context);
          final width = _panelWidth(bounds.maxWidth, insets.left);
          // The narrow edge band inside Android Back has first priority for
          // intentional opening swipes. In the rest of the usable viewport
          // the enclosing recognizer waits twice as long for intent, so
          // horizontal controls inside the page can win the gesture arena.
          final sys = MediaQuery.systemGestureInsetsOf(context);
          final start = math.max(insets.left, sys.left) + 3;
          return RawGestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.translucent,
            gestures: widget.enabled && _route == null
                ? _openGestures(
                    width,
                    noMotion,
                    area: Rect.fromLTRB(
                      start + 36,
                      insets.top,
                      bounds.maxWidth - math.max(sys.right, insets.right) - 3,
                      bounds.maxHeight - math.max(insets.bottom, sys.bottom),
                    ),
                    slopFactor: 2.2,
                  )
                : const {},
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: Listenable.merge([_pull, _route?.animation]),
                  child: widget.child,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(
                      noMotion
                          ? 0
                          : 20 * (_route?.animation?.value ?? _pull.value),
                      0,
                    ),
                    child: child,
                  ),
                ),
                if (widget.enabled && _route == null) ...[
                  AnimatedBuilder(
                    animation: _pull,
                    child: _SidePanel(
                      index: widget.currentIndex,
                      onClose: ([int? _]) {},
                    ),
                    builder: (context, panel) {
                      final v = _pull.value;
                      if (v == 0 || noMotion) return const SizedBox.shrink();
                      // Do not push an OverlayRoute halfway through a touch.
                      // Navigator cancels pointers on push. Preview the same panel
                      // under the finger, then transfer to the true modal on release.
                      return IgnorePointer(
                        child: ExcludeSemantics(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(
                                color: Color.lerp(
                                  Colors.transparent,
                                  _scrim,
                                  Curves.ease.transform(v),
                                )!,
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Transform.translate(
                                  offset: Offset((v - 1) * width, 0),
                                  child: SizedBox(
                                    width: width,
                                    height: double.infinity,
                                    child: panel,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  Positioned(
                    left: start,
                    top: insets.top,
                    bottom: insets.bottom,
                    width: 36,
                    child: RawGestureDetector(
                      key: const ValueKey('qdone-sidebar-swipe-zone'),
                      excludeFromSemantics: true,
                      // Translucent, no child: underlying controls still receive tap,
                      // vertical drags and swipes rejected for direction.
                      behavior: HitTestBehavior.translucent,
                      gestures: _openGestures(width, noMotion),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

double _panelWidth(double viewport, double inset) =>
    math.min(viewport - math.min(56, viewport * .16), 352.0 + inset);

// A positive, predominantly horizontal drag recognizer. An ordinary
// HorizontalDragGestureRecognizer would claim *both* directions even when
// the drawer should not open. Do not select or unfocus on a cancelled pull.
class _OpenSwipe extends OneSequenceGestureRecognizer {
  Rect? area;
  double slopFactor = 1;
  ValueChanged<double>? onDistance;
  void Function(double velocity, bool cancelled)? onEnd;
  int? _pointer;
  Offset _origin = Offset.zero, _delta = Offset.zero;
  bool _accepted = false, _intent = false, _began = false;
  VelocityTracker? _tracker;
  @override
  String get debugDescription => 'QDone open sidebar';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null ||
        (area != null && !area!.contains(event.localPosition))) {
      return;
    }
    _pointer = event.pointer;
    _origin = event.position;
    _delta = Offset.zero;
    _accepted = _intent = _began = false;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    startTrackingPointer(event.pointer, event.transform);
  }

  void _emit() {
    if (!_accepted || !_intent) return;
    _began = true;
    onDistance?.call(math.max(0, _delta.dx));
  }

  @override
  void acceptGesture(int pointer) {
    if (_pointer != pointer) return;
    _accepted = true;
    _emit();
  }

  @override
  void rejectGesture(int pointer) {
    if (_pointer == pointer) _finish(0, true);
  }

  void _finish(double velocity, bool cancelled) {
    final pointer = _pointer;
    if (pointer == null) return;
    final began = _began;
    _pointer = null;
    _tracker = null;
    stopTrackingPointer(pointer);
    if (began) onEnd?.call(velocity, cancelled);
  }

  @override
  void handleEvent(PointerEvent e) {
    if (_pointer != e.pointer) return;
    if (e is PointerMoveEvent) {
      _tracker?.addPosition(e.timeStamp, e.position);
      _delta = e.position - _origin;
      if (!_intent) {
        final slop = computeHitSlop(e.kind, gestureSettings);
        if (_delta.dx < -slop ||
            (_delta.dy.abs() > slop && _delta.dy.abs() > _delta.dx.abs())) {
          resolve(GestureDisposition.rejected);
          _finish(0, true);
          return;
        }
        if (_delta.dx <= slop * slopFactor ||
            _delta.dx <= _delta.dy.abs() * 1.35) {
          return;
        }
        _intent = true;
        resolve(GestureDisposition.accepted);
      }
      _emit();
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      if (!_intent) resolve(GestureDisposition.rejected);
      _finish(
        _tracker?.getVelocity().pixelsPerSecond.dx ?? 0,
        e is PointerCancelEvent,
      );
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

class _DrawerScope extends InheritedWidget {
  const _DrawerScope({
    required this.open,
    required this.opened,
    required super.child,
  });
  final bool opened;
  final VoidCallback? open;
  @override
  bool updateShouldNotify(_DrawerScope oldWidget) =>
      (open == null) != (oldWidget.open == null) || opened != oldWidget.opened;
}

/// Inline slot in the page's own masthead. No extra row or status inset.
class QDoneSidebarButton extends StatelessWidget {
  const QDoneSidebarButton({super.key});
  static bool isOpened(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DrawerScope>()?.opened ??
      false;
  static bool isVisible(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DrawerScope>()?.open != null;
  @override
  Widget build(BuildContext context) {
    final open = context
        .dependOnInheritedWidgetOfExactType<_DrawerScope>()
        ?.open;
    if (open == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: IconButton(
        key: const ValueKey('qdone-sidebar-open'),
        tooltip: 'Открыть боковую панель',
        onPressed: open,
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: AppColors.foreground(context),
          shape: QDoneShape.of(context, radius: 14, cut: 9),
        ),
        icon: const Icon(Icons.menu_rounded),
      ),
    );
  }
}

/// Shrink-wraps inside a calendar OverflowBar, but lets the title wrap or
/// ellipsize when constrained (e.g. nested AppBars retaining a Back button).
class QDoneSidebarTitle extends StatelessWidget {
  const QDoneSidebarTitle({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => QDoneSidebarButton.isVisible(context)
      ? Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const QDoneSidebarButton(),
            Flexible(child: child),
          ],
        )
      : child;
}

const _newChat = -1;
const _motionTime = Duration(milliseconds: 280);

/// A real modal route means system Back closes navigation before a nested
/// page, accessibility focus is trapped inside it, and outside taps cannot
/// accidentally activate content underneath.
class _SidePanelRoute extends PopupRoute<int> {
  _SidePanelRoute({
    required this.index,
    required this.reduced,
    required this.capturedThemes,
    required this.scrim,
    required this.from,
  });

  final int index;
  bool reduced;
  final CapturedThemes capturedThemes;
  final Color scrim;
  final double from;
  bool _dragging = false;

  @override
  Color get barrierColor => scrim;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => 'Закрыть боковую панель';
  @override
  Duration get transitionDuration => reduced ? Duration.zero : _motionTime;
  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : const Duration(milliseconds: 210);

  void updateMotion(bool value) {
    if (reduced == value) return;
    reduced = value;
    final a = controller;
    if (a == null) return;
    a.duration = transitionDuration;
    a.reverseDuration = reverseTransitionDuration;
    if (!value) return;
    // Do not notify the overlay while inherited widgets are being rebuilt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isCurrent || controller == null || !reduced) return;
      if (!_dragging && controller!.status == AnimationStatus.forward) {
        controller!.value = 1;
      }
    });
  }

  void _close([int? choice]) {
    if (isCurrent) navigator!.pop<int>(choice);
  }

  void _beginDrag() {
    if (!isCurrent) return;
    _dragging = true;
    controller!.stop();
  }

  void _drag(double delta, double width) {
    if (!_dragging || !isCurrent) return;
    final animation = controller!;
    animation.value = (animation.value + delta / width).clamp(.001, 1.0);
  }

  void _endDrag(double velocity) {
    if (!_dragging || !isCurrent) return;
    _dragging = false;
    final animation = controller!;
    if (velocity < -440 || (velocity <= 440 && animation.value < .55)) {
      _close();
    } else {
      animation.forward();
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => capturedThemes.wrap(
    LayoutBuilder(
      builder: (context, constraints) {
        final insets = MediaQuery.viewPaddingOf(context);
        // Keep a real tappable strip outside, including on compact phones.
        final panelWidth = _panelWidth(constraints.maxWidth, insets.left);
        return Align(
          alignment: Alignment.centerLeft,
          child: AnimatedBuilder(
            animation: animation,
            child: GestureDetector(
              key: const ValueKey('qdone-sidebar-panel'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _beginDrag(),
              onHorizontalDragUpdate: (event) =>
                  _drag(event.primaryDelta ?? 0, panelWidth),
              onHorizontalDragEnd: (event) =>
                  _endDrag(event.primaryVelocity ?? 0),
              onHorizontalDragCancel: () => _endDrag(440.1),
              child: SizedBox(
                width: panelWidth,
                height: double.infinity,
                child: _SidePanel(index: index, onClose: _close),
              ),
            ),
            builder: (context, child) {
              final instant = MediaQuery.disableAnimationsOf(context);
              final linear = animation.value;
              final t = instant ? 1.0 : linear;
              return Transform.translate(
                offset: Offset((t - 1) * panelWidth, 0),
                child: child,
              );
            },
          ),
        );
      },
    ),
  );

  // Ease the route controller itself, not the gesture's geometry: the panel
  // always remains under the finger when a swipe interrupts the animation.
  @override
  TickerFuture didPush() {
    super.didPush();
    if (from > 0) controller!.value = from;
    return controller!.animateTo(
      1,
      duration: transitionDuration * (1 - from),
      curve: Curves.easeOutCubic,
    );
  }
}

class _SidePanel extends StatefulWidget {
  const _SidePanel({required this.index, required this.onClose});
  final int index;
  final void Function([int?]) onClose;

  @override
  State<_SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<_SidePanel> {
  int? _choice;
  void _select(int index) {
    // Let the new row pick up the light as the drawer slides away. Do not
    // delay navigation or mark a cancelled drag as a selection.
    if (index != _newChat) setState(() => _choice = index);
    widget.onClose(index);
  }

  static const _feather = 60.0;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final safe = MediaQuery.viewPaddingOf(context);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Навигация QDone',
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: IgnorePointer(child: _SidebarGlass(feather: _feather)),
          ),
          Positioned.fill(
            right: 24,
            child: Material(
              color: Colors.transparent,
              child: ListView(
                primary: false,
                padding: EdgeInsets.fromLTRB(
                  safe.left + 16,
                  safe.top + 16,
                  10,
                  safe.bottom + 16,
                ),
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: QDoneBrandText(fontSize: 23, letterSpacing: 2),
                      ),
                      IconButton(
                        key: const ValueKey('qdone-sidebar-close'),
                        tooltip: 'Закрыть боковую панель',
                        onPressed: () => widget.onClose(),
                        constraints: const BoxConstraints(
                          minHeight: 48,
                          minWidth: 48,
                        ),
                        icon: Icon(
                          Icons.keyboard_double_arrow_left_rounded,
                          color: t.foreground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _PanelKey(
                    label: 'Новый чат',
                    icon: Icons.edit_note_rounded,
                    primary: true,
                    onTap: () => _select(_newChat),
                  ),
                  const SizedBox(height: 25),
                  for (var i = 0; i < QDoneDestination.values.length; i++) ...[
                    _PanelKey(
                      label: QDoneDestination.values[i].label,
                      icon: QDoneDestination.values[i].icon,
                      selected: i == (_choice ?? widget.index),
                      onTap: () => _select(i),
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sample the routed page (not the menu text) once, strictly inside the open
/// drawer. The tint fades in the same layer as the body; there is no border
/// or adjacent, separately painted edge strip. No filter exists when closed.
class _SidebarGlass extends StatelessWidget {
  const _SidebarGlass({required this.feather});
  final double feather;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return QDoneFeatheredGlass(
      key: const ValueKey('qdone-sidebar-glass'),
      edge: AxisDirection.right,
      feather: feather,
      tint: t.surface.withValues(alpha: t.isLight ? .68 : .56),
    );
  }
}

class _PanelKey extends StatelessWidget {
  const _PanelKey({
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.primary = false,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final ink = t.foreground;
    final accentInk = Color.lerp(t.primary, ink, t.isLight ? .58 : .72)!;
    // Match the shoulder of «Новая задача»; painting and hit feedback use the
    // same contour at every size and respect the chosen classic/modern style.
    final shape = QDoneShape.of(context, radius: 17, cut: 20);
    final framed = selected || primary;
    // The blurred page is already behind these keys. A thin translucent film
    // takes its colour and detail from the ONE panel filter, not a second
    // GPU pass nor a second opaque Material. Only ink stays fully opaque.
    final wash = selected
        ? (t.isLight ? .095 : .14)
        : primary
        ? (t.isLight ? .045 : .080)
        : 0.0;
    final rim = highContrast
        ? t.foreground.withValues(alpha: framed ? .80 : 0)
        : t.primary.withValues(alpha: selected ? .075 : (primary ? .17 : 0));
    final film = ShapeDecoration(
      shape: shape.copyWith(
        side: BorderSide(color: rim, width: highContrast ? 1.25 : .8),
      ),
      gradient: !highContrast
          ? LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              stops: const [0, .48, 1],
              colors: [
                t.primary.withValues(alpha: wash),
                t.primary.withValues(alpha: wash * .56),
                t.primary.withValues(alpha: wash * .20),
              ],
            )
          : null,
      color: highContrast
          ? (selected
                ? t.mutedSurface
                : (primary ? t.surface : Colors.transparent))
          : null,
    );
    return Semantics(
      key: ValueKey('qdone-sidebar-key-$label'),
      button: true,
      selected: primary ? null : selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 145),
                curve: Curves.easeOutCubic,
                decoration: film,
              ),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              splashFactory: reduceMotion
                  ? NoSplash.splashFactory
                  : InkRipple.splashFactory,
              overlayColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.focused)) {
                  return t.primary.withValues(alpha: highContrast ? .24 : .17);
                }
                if (states.contains(WidgetState.pressed)) {
                  return t.primary.withValues(alpha: .13);
                }
                if (states.contains(WidgetState.hovered)) {
                  return t.primary.withValues(alpha: .07);
                }
                return null;
              }),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        size: 23,
                        color: framed
                            ? accentInk
                            : Color.lerp(t.subdued, ink, .35),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontFamily: AppFonts.text,
                            fontSize: 16,
                            height: 1.22,
                            color: ink,
                            fontWeight: framed
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (!primary) ...[
                        const SizedBox(width: 6),
                        AnimatedOpacity(
                          opacity: selected ? 1 : 0,
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 115),
                          child: Icon(
                            Icons.check_rounded,
                            size: 17,
                            color: accentInk,
                          ),
                        ),
                      ],
                    ],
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
