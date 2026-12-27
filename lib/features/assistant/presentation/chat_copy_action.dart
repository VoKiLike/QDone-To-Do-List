import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/core/theme/app_colors.dart';

/// Copies the user's wording, not the normalized assistant draft.
class ChatCopyAction extends StatefulWidget {
  const ChatCopyAction({super.key, required this.text});
  final String text;

  @override
  State<ChatCopyAction> createState() => _ChatCopyActionState();
}

class _ChatCopyActionState extends State<ChatCopyAction> {
  Timer? _reset;
  bool _copied = false;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Не удалось скопировать сообщение')),
        );
      }
      return;
    }
    if (!mounted) return;
    _reset?.cancel();
    setState(() => _copied = true);
    _reset = Timer(const Duration(milliseconds: 1250), () {
      if (mounted) setState(() => _copied = false);
    });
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
        tooltip: _copied ? 'Скопировано' : 'Скопировать сообщение',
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
