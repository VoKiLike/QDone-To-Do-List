import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/core/theme/app_colors.dart';

/// Copies explicitly selected text, never sends or saves it.
class ChatCopyAction extends StatefulWidget {
  const ChatCopyAction({
    super.key,
    required this.text,
    this.tooltip = 'Скопировать сообщение',
    this.failureMessage = 'Не удалось скопировать сообщение',
    this.onCopy,
  });
  final String text;
  final String tooltip;
  final String failureMessage;
  final Future<bool> Function(String)? onCopy;

  @override
  State<ChatCopyAction> createState() => _ChatCopyActionState();
}

class _ChatCopyActionState extends State<ChatCopyAction> {
  Timer? _reset;
  bool _copied = false;

  Future<void> _copy() async {
    final snapshot = widget.text;
    try {
      final copy = widget.onCopy;
      if (copy == null) {
        await Clipboard.setData(ClipboardData(text: snapshot));
      } else if (!await copy(snapshot)) {
        throw PlatformException(code: 'copy_failed');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(widget.failureMessage)));
      }
      return;
    }
    if (!mounted || snapshot != widget.text) return;
    _reset?.cancel();
    setState(() => _copied = true);
    _reset = Timer(const Duration(milliseconds: 1250), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void didUpdateWidget(covariant ChatCopyAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _reset?.cancel();
      _copied = false;
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return Semantics(
      liveRegion: _copied,
      child: IconButton(
        tooltip: _copied ? 'Скопировано' : widget.tooltip,
        // Keep the glyph quiet without shrinking the tap target.
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        onPressed: _copy,
        icon: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          child: Icon(
            _copied ? Icons.check_rounded : Icons.content_copy_rounded,
            key: ValueKey(_copied),
            size: 16,
            color: _copied ? t.primary : t.subdued,
          ),
        ),
      ),
    );
  }
}
