import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Held state follows the pointer, not a timer after dismissal.
class QDoneCloseButton extends StatefulWidget {
  const QDoneCloseButton({
    super.key,
    required this.onPressed,
    this.tooltip = 'Закрыть',
    this.iconSize = 22,
  });

  final VoidCallback? onPressed;
  final String tooltip;
  final double iconSize;

  @override
  State<QDoneCloseButton> createState() => _QDoneCloseButtonState();
}

class _QDoneCloseButtonState extends State<QDoneCloseButton> {
  int? _heldPointer;
  Offset? _downAt;

  @override
  void didUpdateWidget(covariant QDoneCloseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) {
      // The update already rebuilds this State. Do not start a state change
      // callback when the descendant button updates its disabled state.
      _heldPointer = null;
      _downAt = null;
    }
  }

  void _down(PointerDownEvent event) {
    if (widget.onPressed == null ||
        _heldPointer != null ||
        event.buttons != kPrimaryButton) {
      return;
    }
    setState(() {
      _heldPointer = event.pointer;
      _downAt = event.position;
    });
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _heldPointer &&
        (event.position - _downAt!).distance > kTouchSlop) {
      _release(event);
    }
  }

  void _release(PointerEvent event) {
    if (event.pointer != _heldPointer) return;
    setState(() {
      _heldPointer = null;
      _downAt = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // In QDone the semantic 'error' slot carries the amber warning hue.
    // Close needs a deliberately red signal in every palette.
    final red = Theme.of(context).brightness == Brightness.light
        ? const Color(0xFFC22E46)
        : const Color(0xFFFF687A);
    final held = _heldPointer != null && widget.onPressed != null;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 110),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: red.withValues(alpha: held ? .30 : 0),
              blurRadius: held ? 10 : 0,
            ),
          ],
        ),
        child: IconButton(
          tooltip: widget.tooltip,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            overlayColor: red,
          ),
          onPressed: widget.onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  widget.onPressed!();
                },
          icon: Icon(Icons.close_rounded, size: widget.iconSize),
        ),
      ),
    );
  }
}
