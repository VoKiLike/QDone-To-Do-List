import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/perf/navigation_probe.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/shared/components/qdone_destinations.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/app_fonts.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';

// Extend only the frosted surface into the page. The 60dp controls stay
// anchored above the system inset, with the ramp finished by their hitboxes.
const double _frostRise = 40;
const double _frostFeather = _frostRise + 8;
const double _navBarHeight = 72;
const double _navTotalHeight = 116;
const double _defaultLabelHeight = (_navBarHeight - 10) / 3;
const double _positionTolerance = 0.000001;

class QDoneShell extends StatelessWidget {
  const QDoneShell({
    super.key,
    required this.navigationShell,
    this.dockStyle = DockStyle.liquid,
    this.onNewChat,
  });

  final DockStyle dockStyle;
  final VoidCallback? onNewChat;
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final sidebar = dockStyle == DockStyle.sidebar;
    final inChat =
        navigationShell.currentIndex == QDoneDestination.assistant.index;
    // In a conversation the keyboard and composer take priority over a dock.
    final composing = inChat && MediaQuery.viewInsetsOf(context).bottom > 0;
    return LiquidBackground(
      limitDecorativeMotion: dockStyle == DockStyle.frost && !composing,
      child: QDoneSidebarHost(
        enabled: sidebar,
        currentIndex: navigationShell.currentIndex,
        onSelect: (index) => _selectBranch(navigationShell, index),
        onNewChat: () {
          onNewChat?.call();
          _selectBranch(navigationShell, QDoneDestination.assistant.index);
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // Preserve the visible content through the Wave notch / frosted glass.
          extendBody:
              !composing &&
              (dockStyle == DockStyle.liquid || dockStyle == DockStyle.frost),
          body: SafeArea(
            top: false, // Each pinned page header owns the system status inset.
            bottom: false,
            child: navigationShell,
          ),
          bottomNavigationBar: sidebar || composing
              ? null
              : RepaintBoundary(
                  key: TourTarget.dock.key,
                  child: _DockLift(
                    style: dockStyle,
                    navigationShell: navigationShell,
                  ),
                ),
        ),
      ),
    );
  }
}

void _selectBranch(StatefulNavigationShell shell, int index) {
  if (index != shell.currentIndex) {
    FocusManager.instance.primaryFocus?.unfocus();
  }
  NavigationProbe.begin(shell.currentIndex, index);
  shell.goBranch(index, initialLocation: index == shell.currentIndex);
}

class _LiquidQDoneNavigation extends StatelessWidget {
  const _LiquidQDoneNavigation({
    required this.navigationShell,
    required this.style,
  });
  final DockStyle style;

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    const items = QDoneDestination.values;

    void select(int index) => _selectBranch(navigationShell, index);

    final navigationBar = style == DockStyle.liquid
        ? _CurvedLiquidNavigationBar(
            items: items,
            index: navigationShell.currentIndex,
            isLight: isLight,
            onTap: select,
          )
        : _BenchDock(
            items: items,
            index: navigationShell.currentIndex,
            style: style,
            onTap: select,
          );

    // Keep the surface flush with the phone and the controls inside *all*
    // system insets, even with gesture navigation or a landscape side bar.
    final insets = MediaQuery.viewPaddingOf(context);
    if (style == DockStyle.frost) {
      // One tightly clipped filter covers both the passive upper lip and
      // gesture strip. Padding doesn't hit-test itself: through the lip the
      // user can still tap/scroll the list. An opaque accessibility surface
      // has no feather, so do not enlarge it.
      final rise = MediaQuery.highContrastOf(context) ? 0.0 : _frostRise;
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: QDoneFeatheredGlass(
                key: const ValueKey('frost-feathered-glass'),
                edge: AxisDirection.up,
                feather: _frostFeather,
                tint: AppColors.navBarFor(context).withValues(alpha: .82),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              insets.left,
              rise,
              insets.right,
              insets.bottom,
            ),
            child: navigationBar,
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.only(left: insets.left, right: insets.right),
          child: navigationBar,
        ),
        if (insets.bottom > 0)
          ColoredBox(
            color: AppColors.navBarFor(context),
            child: SizedBox(height: insets.bottom, width: double.infinity),
          ),
      ],
    );
  }
}

class _CurvedLiquidNavigationBar extends StatefulWidget {
  const _CurvedLiquidNavigationBar({
    required this.items,
    required this.index,
    required this.isLight,
    required this.onTap,
  }) : assert(items.length > 0),
       assert(index >= 0 && index < items.length);

  final List<QDoneDestination> items;
  final int index;
  final bool isLight;
  final ValueChanged<int> onTap;

  @override
  State<_CurvedLiquidNavigationBar> createState() =>
      _CurvedLiquidNavigationBarState();
}

class _CurvedLiquidNavigationBarState extends State<_CurvedLiquidNavigationBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animationController;
  late double _pos, _startingPos;
  late int _endingIndex, _visibleIndex;
  double _hide = 0, _startingHide = 0;
  bool _reduceMotion = false;

  int get _length => widget.items.length;

  @override
  void initState() {
    super.initState();
    _pos = _startingPos = widget.index / _length;
    _endingIndex = _visibleIndex = widget.index;
    _animationController = AnimationController(vsync: this, value: _pos)
      ..addListener(_syncAnimationState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _animationController.isAnimating) {
      _animateToIndex(widget.index);
    }
  }

  @override
  void didUpdateWidget(covariant _CurvedLiquidNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != _endingIndex) {
      _animateToIndex(widget.index);
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _syncAnimationState() {
    final next = _animationController.value;
    final travel = _endingIndex / _length - _startingPos;
    final t = travel.abs() <= _positionTolerance
        ? 1.0
        : ((next - _startingPos) / travel).clamp(0.0, 1.0).toDouble();
    setState(() {
      _pos = next;
      // Original v0.5.12: the old orb sinks, its glyph is exchanged unseen
      // at mid-travel, and the new orb surfaces. Retarget from this very
      // frame rather than blocking a fast second tap for 600 ms.
      _hide = t < .5
          ? _startingHide + (1 - _startingHide) * 2 * t
          : 2 * (1 - t);
      if (t >= .5) _visibleIndex = _endingIndex;
    });
  }

  void _animateToIndex(int index) {
    final newPosition = index / _length;
    _startingPos = _pos;
    _startingHide = _hide;
    _endingIndex = index;
    if (_reduceMotion || (newPosition - _pos).abs() <= _positionTolerance) {
      _startingPos = newPosition;
      _startingHide = _hide = 0;
      _visibleIndex = index;
      _animationController.value = newPosition;
      return;
    }
    _animationController.animateTo(
      newPosition,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final bottomFactor = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => .45,
      _ => .55,
    };
    final labelHeight = MediaQuery.textScalerOf(
      context,
    ).scale(11).clamp(_defaultLabelHeight, double.infinity);
    final extraHeight = labelHeight - _defaultLabelHeight;
    final inactiveColor = AppColors.foreground(
      context,
    ).withValues(alpha: widget.isLight ? 0.84 : 0.76);
    final labelStyle = TextStyle(
      color: inactiveColor,
      fontFamily: AppFonts.text,
      fontSize: 11,
      height: 1,
      fontWeight: FontWeight.w800,
      letterSpacing: 0,
    );
    final barColor = AppColors.navBarFor(
      context,
    ).withValues(alpha: widget.isLight ? 0.98 : 0.96);
    final borderColor = AppColors.navBorderFor(
      context,
    ).withValues(alpha: widget.isLight ? 1 : 0.90);

    return SizedBox(
      height: _navTotalHeight + extraHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: <Widget>[
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _navBarHeight + extraHeight,
                child: CustomPaint(
                  foregroundPainter: _CurvedLiquidNavBorderPainter(
                    startingLoc: _pos,
                    itemsLength: _length,
                    textDirection: textDirection,
                    bottomFactor: bottomFactor,
                    borderColor: borderColor,
                  ),
                  child: ClipPath(
                    key: const ValueKey('wave-dock-surface'),
                    clipper: _CurvedLiquidNavClipper(
                      startingLoc: _pos,
                      itemsLength: _length,
                      textDirection: textDirection,
                      bottomFactor: bottomFactor,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: barColor,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: widget.isLight ? 0.14 : 0.28,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _navBarHeight + extraHeight,
                child: Row(
                  children: <Widget>[
                    for (var index = 0; index < widget.items.length; index++)
                      _CurvedLiquidNavItemWidget(
                        onTap: widget.onTap,
                        selected: index == widget.index,
                        distance: (_pos * _length - index)
                            .abs()
                            .clamp(0.0, 1.0)
                            .toDouble(),
                        labelHeight: labelHeight,
                        index: index,
                        icon: widget.items[index].icon,
                        label: widget.items[index].label,
                        iconColor: inactiveColor,
                        labelStyle: labelStyle,
                      ),
                  ],
                ),
              ),
              Positioned(
                // Position the bubble where it is painted: a Transform inside
                // an offscreen box would leave its raised half untappable.
                bottom:
                    _navBarHeight +
                    extraHeight -
                    _orbRadius(maxWidth / _length) +
                    4,
                left: textDirection == TextDirection.rtl
                    ? null
                    : _pos * maxWidth,
                right: textDirection == TextDirection.rtl
                    ? _pos * maxWidth
                    : null,
                width: maxWidth / _length,
                child: Center(
                  child: IgnorePointer(
                    ignoring:
                        (_pos - widget.index / _length).abs() >
                        _positionTolerance,
                    child: ExcludeSemantics(
                      // represented by the labelled tab below
                      child: ExcludeFocus(
                        child: GestureDetector(
                          onTap: () => widget.onTap(widget.index),
                          child: Transform.translate(
                            key: const ValueKey('wave-orb-travel'),
                            offset: Offset(0, _hide * 80),
                            child: Opacity(
                              key: const ValueKey('wave-orb-opacity'),
                              opacity: 1 - _hide,
                              child: _FloatingLiquidButton(
                                icon: widget.items[_visibleIndex].icon,
                                isLight: widget.isLight,
                                radius: _orbRadius(maxWidth / _length),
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
        },
      ),
    );
  }
}

class _FloatingLiquidButton extends StatelessWidget {
  const _FloatingLiquidButton({
    required this.icon,
    required this.isLight,
    required this.radius,
  });
  final double radius;

  final IconData icon;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: AppColors.liquidGradientFor(context),
          border: Border.all(
            color: Colors.white.withValues(alpha: isLight ? 0.58 : 0.34),
            width: 1.2,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppColors.primaryFor(context).withValues(alpha: 0.34),
              blurRadius: 18,
              offset: const Offset(0, 9),
            ),
          ],
        ),
        child: SizedBox(
          width: radius * 2,
          height: radius * 2,
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }
}

class _CurvedLiquidNavItemWidget extends StatelessWidget {
  const _CurvedLiquidNavItemWidget({
    required this.onTap,
    required this.selected,
    required this.distance,
    required this.labelHeight,
    required this.index,
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.labelStyle,
  });

  final ValueChanged<int> onTap;
  final bool selected;
  final double distance;
  final double labelHeight;
  final int index;
  final IconData icon;
  final String label;
  final Color iconColor;
  final TextStyle labelStyle;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            onTap: () => onTap(index),
            containedInkWell: true,
            radius: 25,
            // Wave keeps its travelling geometry as the selection cue, without
            // a second ripple or squash layered on the page transition.
            highlightColor: Colors.transparent,
            splashColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Center(
                    child: distance <= _positionTolerance
                        ? null
                        : Transform.translate(
                            offset: Offset(0, (1 - distance) * 40),
                            child: Opacity(
                              opacity: distance,
                              child: Icon(icon, color: iconColor, size: 24),
                            ),
                          ),
                  ),
                ),
                SizedBox(
                  height: labelHeight,
                  child: Align(
                    alignment: Alignment.center,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CurvedLiquidNavClipper extends CustomClipper<Path> {
  const _CurvedLiquidNavClipper({
    required this.startingLoc,
    required this.itemsLength,
    required this.textDirection,
    required this.bottomFactor,
  });

  final double startingLoc;
  final int itemsLength;
  final TextDirection textDirection;
  final double bottomFactor;

  @override
  Path getClip(Size size) {
    return _buildCurvedNavPath(
      size: size,
      startingLoc: startingLoc,
      itemsLength: itemsLength,
      textDirection: textDirection,
      bottomFactor: bottomFactor,
    );
  }

  @override
  bool shouldReclip(covariant _CurvedLiquidNavClipper oldClipper) {
    return oldClipper.startingLoc != startingLoc ||
        oldClipper.itemsLength != itemsLength ||
        oldClipper.textDirection != textDirection ||
        oldClipper.bottomFactor != bottomFactor;
  }
}

class _CurvedLiquidNavBorderPainter extends CustomPainter {
  const _CurvedLiquidNavBorderPainter({
    required this.startingLoc,
    required this.itemsLength,
    required this.textDirection,
    required this.bottomFactor,
    required this.borderColor,
  });

  final double startingLoc;
  final int itemsLength;
  final TextDirection textDirection;
  final double bottomFactor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildCurvedNavPath(
      size: size,
      startingLoc: startingLoc,
      itemsLength: itemsLength,
      textDirection: textDirection,
      bottomFactor: bottomFactor,
    );
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CurvedLiquidNavBorderPainter oldDelegate) {
    return oldDelegate.startingLoc != startingLoc ||
        oldDelegate.itemsLength != itemsLength ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.bottomFactor != bottomFactor;
  }
}

double _orbRadius(double slot) => (slot / 2 - 8).clamp(1.0, 29.0).toDouble();

Path _buildCurvedNavPath({
  required Size size,
  required double startingLoc,
  required int itemsLength,
  required TextDirection textDirection,
  required double bottomFactor,
}) {
  final fraction = startingLoc + .5 / itemsLength;
  final centre =
      size.width *
      (textDirection == TextDirection.rtl ? 1 - fraction : fraction);
  // Same pair of cubics/control points as 0.5.12. Its three-cell dock used
  // 20% viewport width for the well and 5% for each shoulder. Four adaptive
  // cells require clipping the outer shoulder at the first/last viewport
  // edge; large tablets must not turn the well into a screen-wide valley.
  final w = math.min(size.width, 440.0);
  final half = w * .10;
  final shoulder = w * .05;
  final left = centre - half, right = centre + half;
  final base = math.min(size.height, _navBarHeight);
  final y = base * bottomFactor;
  return Path()
    ..moveTo(0, 0)
    ..lineTo(math.max(0.0, left - shoulder), 0)
    ..cubicTo(left + .4 * half, base * .05, left, y, centre, y)
    ..cubicTo(
      right,
      y,
      right - .4 * half,
      base * .05,
      math.min(size.width, right + shoulder),
      0,
    )
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
}

/// Replaces a single bar only when it is below the screen; no double-hit
/// regions or simultaneous old/new navigators. Further picks coalesce.
class _DockLift extends StatefulWidget {
  const _DockLift({required this.style, required this.navigationShell});
  final DockStyle style;
  final StatefulNavigationShell navigationShell;
  @override
  State<_DockLift> createState() => _DockLiftState();
}

class _DockLiftState extends State<_DockLift>
    with SingleTickerProviderStateMixin {
  late DockStyle shown = widget.style;
  late final AnimationController lift =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 145),
        reverseDuration: const Duration(milliseconds: 200),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) {
          setState(() => shown = widget.style);
          lift.reverse();
        }
      });
  bool reduce = false;
  void sync() {
    if (reduce) {
      lift.stop();
      lift.value = 0;
      shown = widget.style;
    } else if (shown != widget.style) {
      lift.forward();
    } else if (lift.status == AnimationStatus.forward) {
      lift.reverse();
    }
  }

  @override
  void didUpdateWidget(_DockLift old) {
    super.didUpdateWidget(old);
    if (old.style != widget.style) sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) sync();
  }

  @override
  void dispose() {
    lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(0, 1.08),
      ).chain(CurveTween(curve: Curves.easeInOutCubic)).animate(lift),
      child: _LiquidQDoneNavigation(
        navigationShell: widget.navigationShell,
        style: shown,
      ),
    ),
  );
}

class _BenchDock extends StatelessWidget {
  const _BenchDock({
    required this.items,
    required this.index,
    required this.style,
    required this.onTap,
  });
  final List<QDoneDestination> items;
  final int index;
  final DockStyle style;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final keys = style == DockStyle.tabs;
    final glass = style == DockStyle.frost;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    if (glass) {
      return _FrostDock(
        items: items,
        index: index,
        duration: duration,
        onTap: onTap,
      );
    }
    return Material(
      color: t.navBar,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.navBorder)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 7),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Semantics(
                      selected: i == index,
                      button: true,
                      label: items[i].label,
                      onTap: () => onTap(i),
                      child: ExcludeSemantics(
                        child: Tooltip(
                          message: items[i].label,
                          excludeFromSemantics: true,
                          child: InkWell(
                            onTap: () => onTap(i),
                            borderRadius: BorderRadius.circular(10),
                            child: AnimatedContainer(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              constraints: const BoxConstraints(minHeight: 60),
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(
                                color: keys && i == index
                                    ? t.primary.withValues(alpha: .15)
                                    : keys
                                    ? t.elevatedSurface
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: keys
                                    ? Border(
                                        top: BorderSide(
                                          color: i == index
                                              ? t.primary
                                              : t.line,
                                        ),
                                        bottom: BorderSide(
                                          color: i == index
                                              ? t.primary
                                              : t.line,
                                          width: i == index ? 1 : 3,
                                        ),
                                      )
                                    : null,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedSlide(
                                    duration: duration,
                                    offset: keys && i == index
                                        ? const Offset(0, .055)
                                        : Offset.zero,
                                    child: Icon(
                                      items[i].icon,
                                      size: 24,
                                      color: i == index ? t.primary : t.subdued,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    items[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppFonts.text,
                                      fontSize: 11,
                                      height: 1,
                                      fontWeight: FontWeight.w800,
                                      color: t.foreground,
                                    ),
                                  ),
                                  if (!keys)
                                    AnimatedContainer(
                                      duration: duration,
                                      curve: Curves.easeOutCubic,
                                      margin: const EdgeInsets.only(top: 5),
                                      width: i == index ? 27 : 5,
                                      height: 2,
                                      decoration: BoxDecoration(
                                        color: i == index ? t.primary : t.line,
                                        borderRadius: BorderRadius.circular(1),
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
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One compact lens travels between tab centres; the whole 50dp-high cell
/// remains an accessible tap target. One feathered filter samples the page.
class _FrostDock extends StatelessWidget {
  const _FrostDock({
    required this.items,
    required this.index,
    required this.duration,
    required this.onTap,
  });
  final List<QDoneDestination> items;
  final int index;
  final Duration duration;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return SizedBox(
      height: 60,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: AnimatedAlign(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional(
                      -1.0 + 2.0 * index / (items.length - 1),
                      0,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: 1 / items.length,
                      child: Center(
                        heightFactor: 1,
                        child: Container(
                          key: const ValueKey('frost-active-lens'),
                          width: 38,
                          height: 30,
                          decoration: BoxDecoration(
                            color: t.primary.withValues(
                              alpha: t.isLight ? .11 : .18,
                            ),
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == index,
                            label: items[i].label,
                            onTap: () => onTap(i),
                            child: ExcludeSemantics(
                              child: Tooltip(
                                message: items[i].label,
                                excludeFromSemantics: true,
                                child: InkResponse(
                                  containedInkWell: false,
                                  radius: 22,
                                  highlightShape: BoxShape.circle,
                                  highlightColor: t.primary.withValues(
                                    alpha: .14,
                                  ),
                                  splashColor: t.primary.withValues(alpha: .22),
                                  splashFactory: InkRipple.splashFactory,
                                  onTap: () => onTap(i),
                                  child: SizedBox.expand(
                                    child: Center(
                                      child: Icon(
                                        items[i].icon,
                                        size: 23,
                                        color: i == index
                                            ? t.primary
                                            : t.subdued,
                                      ),
                                    ),
                                  ),
                                ),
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
        ],
      ),
    );
  }
}
