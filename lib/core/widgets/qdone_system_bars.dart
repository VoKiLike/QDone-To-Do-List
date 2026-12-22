import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';

/// App content owns the status-bar background. System glyphs follow the
/// selected QDone palette (not necessarily the OS appearance).
class QDoneSystemBars extends StatelessWidget {
  const QDoneSystemBars({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: QDoneAppearance.systemBarsFor(Theme.of(context).brightness),
      child: child,
    );
  }
}
