import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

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

class _QDoneSidebarHostState extends State<QDoneSidebarHost> {
  _SidePanelRoute? _route;

  Future<void> _open() async {
    if (!widget.enabled || _route != null) return;
    final nav = Navigator.of(context, rootNavigator: true);
    final route = _SidePanelRoute(
      index: widget.currentIndex,
      reduced: MediaQuery.disableAnimationsOf(context),
      capturedThemes: InheritedTheme.capture(from: context, to: nav.context),
      scrim: Colors.black.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? .32 : .18,
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _route = route;
    final result = nav.push<int>(route);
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
    if (!widget.enabled && oldWidget.enabled) _removeRoute(_route);
  }

  @override
  void dispose() {
    _removeRoute(_route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final noMotion = MediaQuery.disableAnimationsOf(context);
    return _DrawerScope(
      open: widget.enabled ? _open : null,
      child: AnimatedBuilder(
        animation: _route?.animation ?? kAlwaysDismissedAnimation,
        child: Column(
          children: [
            if (widget.enabled)
              _PinnedNavigationHeader(index: widget.currentIndex),
            Expanded(
              key: const ValueKey('stable-sidebar-page'),
              // The header consumes the status inset once; every branch
              // otherwise receives its original insets and navigation tree.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: widget.enabled,
                child: widget.child,
              ),
            ),
          ],
        ),
        builder: (_, child) => Transform.translate(
          offset: Offset(
            noMotion ? 0 : 20 * (_route?.animation?.value ?? 0),
            0,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DrawerScope extends InheritedWidget {
  const _DrawerScope({required this.open, required super.child});
  final VoidCallback? open;
  @override
  bool updateShouldNotify(_DrawerScope oldWidget) =>
      (open == null) != (oldWidget.open == null);
}

/// Opening is explicit (no full-height edge listener stealing Android Back
/// or swipes in Calendar). Once presented the panel follows a closing swipe.
class _QDoneSidebarHostButton extends StatelessWidget {
  const _QDoneSidebarHostButton();
  @override
  Widget build(BuildContext context) {
    final open = context
        .dependOnInheritedWidgetOfExactType<_DrawerScope>()
        ?.open;
    if (open == null) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('qdone-sidebar-open'),
      tooltip: 'Открыть боковую панель',
      onPressed: open,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: AppColors.foreground(context),
        shape: QDoneShape.of(context, radius: 14, cut: 9),
      ),
      icon: const Icon(Icons.menu_rounded),
    );
  }
}

const _newChat = -1;
const _motionTime = Duration(milliseconds: 280);

class _PinnedNavigationHeader extends StatelessWidget {
  const _PinnedNavigationHeader({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return Material(
      color: t.surface.withValues(
        alpha: MediaQuery.highContrastOf(context) ? 1 : .84,
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              const _QDoneSidebarHostButton(),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  QDoneDestination.values[index].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppFonts.text,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: t.subdued,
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

/// A real modal route means system Back closes navigation before a nested
/// page, accessibility focus is trapped inside it, and outside taps cannot
/// accidentally activate content underneath.
class _SidePanelRoute extends PopupRoute<int> {
  _SidePanelRoute({
    required this.index,
    required this.reduced,
    required this.capturedThemes,
    required this.scrim,
  });

  final int index;
  bool reduced;
  final CapturedThemes capturedThemes;
  final Color scrim;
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
        final panelWidth = math.min(
          constraints.maxWidth - math.min(56, constraints.maxWidth * .16),
          352.0 + insets.left,
        );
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
    return controller!.animateTo(
      1,
      duration: transitionDuration,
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

  static const _feather = 22.0;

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
            right: _feather,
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

  static final _blur = ImageFilter.blur(sigmaX: 9, sigmaY: 9);

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    if (MediaQuery.highContrastOf(context)) {
      return ColoredBox(color: t.surface);
    }
    // Leave the page visible without allowing its glyphs to compete with the
    // controls. Light surfaces need more tint over dark, high-contrast ink.
    final tint = t.surface.withValues(alpha: t.isLight ? .68 : .56);
    return ClipRect(
      child: BackdropFilter(
        key: const ValueKey('qdone-sidebar-glass'),
        filter: _blur,
        child: CustomPaint(painter: _GlassCoat(tint, feather)),
      ),
    );
  }
}

/// BackdropFilter already isolates the sampled pixels in its own layer. Draw
/// the mask directly into that layer: both the tint *and* the blur dissolve
/// into the untouched page. ShaderMask/Opacity would allocate an extra layer.
class _GlassCoat extends CustomPainter {
  const _GlassCoat(this.tint, this.feather);
  final Color tint;
  final double feather;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = tint);
    final edge = Rect.fromLTRB(
      math.max(0, size.width - feather),
      0,
      size.width,
      size.height,
    );
    const mask = LinearGradient(
      colors: [Colors.white, Color(0x88FFFFFF), Color(0x00FFFFFF)],
      stops: [0, .48, 1],
    );
    canvas.drawRect(
      edge,
      Paint()
        ..shader = mask.createShader(edge)
        ..blendMode = BlendMode.dstIn,
    );
  }

  @override
  bool shouldRepaint(_GlassCoat old) =>
      old.tint != tint || old.feather != feather;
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
        : t.primary.withValues(alpha: selected ? .12 : (primary ? .21 : 0));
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
