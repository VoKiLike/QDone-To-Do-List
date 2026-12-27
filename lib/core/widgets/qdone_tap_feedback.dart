import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kTouchSlop, kPrimaryButton;

typedef QDoneTapFeedbackBuilder =
    Widget Function(BuildContext context, bool tapped);

class QDoneTapFeedback extends StatefulWidget {
  const QDoneTapFeedback({
    super.key,
    required this.onTap,
    required this.builder,
    this.borderRadius,
    this.customBorder,
    this.duration = const Duration(milliseconds: 200),
    this.focusColor,
    this.hoverColor,
    this.autofocus = false,
    this.focusNode,
  }) : assert(borderRadius == null || customBorder == null);

  final VoidCallback? onTap;
  final QDoneTapFeedbackBuilder builder;
  final BorderRadius? borderRadius;
  final ShapeBorder? customBorder;
  final Duration duration;
  final Color? focusColor;
  final Color? hoverColor;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<QDoneTapFeedback> createState() => _QDoneTapFeedbackState();
}

class _QDoneTapFeedbackState extends State<QDoneTapFeedback> {
  Timer? _timer;
  int? _pointer;
  Offset _origin = Offset.zero;
  bool _flash = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant QDoneTapFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null) {
      _timer?.cancel();
      _pointer = null;
      _flash = false;
      _hovered = false;
      _focused = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Raw down paints on the first frame, even inside a scrollable. InkWell
  // alone owns activation/keyboard/semantics and the gesture arena: dragging
  // must never execute an action. Do not trigger haptics from this observer.
  void _down(PointerDownEvent e) {
    if (widget.onTap == null ||
        _pointer != null ||
        e.buttons != kPrimaryButton) {
      return;
    }
    _timer?.cancel();
    setState(() {
      _flash = false;
      _origin = e.position;
      _pointer = e.pointer;
    });
  }

  void _release(int pointer) {
    if (_pointer == pointer) setState(() => _pointer = null);
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final box = context.findRenderObject();
    if ((e.position - _origin).distanceSquared > kTouchSlop * kTouchSlop ||
        (box is RenderBox &&
            !(Offset.zero & box.size).contains(e.localPosition))) {
      _release(e.pointer);
    }
  }

  void _handleTap() {
    final onTap = widget.onTap;
    if (onTap == null) return;
    _timer?.cancel();
    setState(() => _flash = true);
    // Start before onTap: that callback may synchronously replace this route.
    _timer = Timer(widget.duration, () {
      if (mounted && _flash) setState(() => _flash = false);
    });
    onTap();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = widget.onTap != null;
    final baseShape =
        widget.customBorder ??
        RoundedRectangleBorder(
          borderRadius: widget.borderRadius ?? BorderRadius.zero,
        );
    final ink = theme.colorScheme.primary;
    final highlightFocus = _focused && enabled;
    final foregroundShape = highlightFocus && baseShape is OutlinedBorder
        ? baseShape.copyWith(
            side: BorderSide(color: widget.focusColor ?? ink, width: 2),
          )
        : baseShape;
    return Listener(
      onPointerDown: _down,
      onPointerUp: (e) => _release(e.pointer),
      onPointerCancel: (e) => _release(e.pointer),
      onPointerMove: _move,
      child: Material(
        color: Colors.transparent,
        shape: widget.customBorder,
        borderRadius: widget.borderRadius,
        child: InkWell(
          onTap: enabled ? _handleTap : null,
          onTapCancel: enabled
              ? () {
                  final pointer = _pointer;
                  if (pointer != null) _release(pointer);
                }
              : null,
          autofocus: widget.autofocus,
          focusNode: widget.focusNode,
          onHover: (value) {
            if (widget.onTap != null && mounted && _hovered != value) {
              setState(() => _hovered = value);
            }
          },
          onFocusChange: (value) {
            if (widget.onTap != null && mounted && _focused != value) {
              setState(() => _focused = value);
            }
          },
          borderRadius: widget.borderRadius,
          customBorder: widget.customBorder,
          splashFactory: NoSplash.splashFactory,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          // A foreground overlay stays visible over opaque task rows/gradient
          // keys. Hover and focus are distinct from a successful press.
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: foregroundShape,
              color: highlightFocus
                  ? ink.withValues(alpha: .065)
                  : enabled && _hovered
                  ? widget.hoverColor ?? ink.withValues(alpha: .095)
                  : null,
            ),
            child: widget.builder(
              context,
              enabled && (_pointer != null || _flash),
            ),
          ),
        ),
      ),
    );
  }
}

class QDoneMaterialTapFeedback extends StatelessWidget {
  const QDoneMaterialTapFeedback({
    super.key,
    required this.onTap,
    required this.semanticLabel,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.flashColor,
    this.tappedScale = 0.98,
  });

  final VoidCallback? onTap;
  final String semanticLabel;
  final Widget child;
  final BorderRadius borderRadius;
  final Color? flashColor;
  final double tappedScale;

  @override
  Widget build(BuildContext context) {
    final color =
        flashColor ??
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.22);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: QDoneTapFeedback(
        onTap: onTap,
        borderRadius: borderRadius,
        builder: (context, tapped) {
          return AnimatedScale(
            scale: tapped && onTap != null ? tappedScale : 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: Stack(
              fit: StackFit.passthrough,
              children: <Widget>[
                ExcludeSemantics(
                  child: IgnorePointer(ignoring: true, child: child),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: tapped ? color : Colors.transparent,
                        borderRadius: borderRadius,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
