import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_colors.dart';

/// The composer itself is the surface: only the glyph has a visual state.
class ChatSendArrow extends StatefulWidget {
  const ChatSendArrow({
    super.key,
    required this.stopping,
    required this.onPressed,
  });

  final bool stopping;
  final VoidCallback? onPressed;

  @override
  State<ChatSendArrow> createState() => _ChatSendArrowState();
}

class _ChatSendArrowState extends State<ChatSendArrow>
    with SingleTickerProviderStateMixin {
  final _states = WidgetStatesController();
  late final _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 85),
    reverseDuration: const Duration(milliseconds: 155),
  );
  bool _held = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_handleStates);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && (_press.isAnimating || _press.value != 0)) {
      _press.value = 0;
    }
  }

  void _handleStates() {
    final held = _states.value.contains(WidgetState.pressed);
    if (held == _held) return;
    _held = held;
    if (_reduceMotion) return;
    if (held) {
      _press.forward();
    } else {
      _press.reverse();
    }
  }

  void _activate() {
    if (!_reduceMotion) {
      // A quick tap (including keyboard activation) should still be seen
      // when the parent clears the text and disables send in the same frame.
      if (_press.value < .72) _press.value = .72;
      _press.reverse();
    }
    widget.onPressed?.call();
  }

  @override
  void dispose() {
    _states.removeListener(_handleStates);
    _states.dispose();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        statesController: _states,
        onPressed: widget.onPressed == null ? null : _activate,
        tooltip: widget.stopping ? 'Остановить ответ' : 'Отправить',
        style: ButtonStyle(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: const WidgetStatePropertyAll(BorderSide.none),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return Color.alphaBlend(
                t.subdued.withValues(alpha: .70),
                t.elevatedSurface,
              );
            }
            if (states.contains(WidgetState.focused) ||
                states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.pressed)) {
              return t.foreground;
            }
            return t.primary;
          }),
        ),
        icon: AnimatedBuilder(
          animation: _press,
          child: Icon(
            widget.stopping ? Icons.stop_rounded : Icons.arrow_upward_rounded,
            size: 25,
          ),
          builder: (_, glyph) {
            final phase = Curves.easeOut.transform(_press.value);
            return Transform.scale(scale: 1 - .16 * phase, child: glyph);
          },
        ),
      ),
    );
  }
}
