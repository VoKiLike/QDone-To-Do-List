import 'package:flutter_test/flutter_test.dart';

/// Leave the ambient painter ticking. Wait only for finite route/dock animations.
/// Several engine turns let animation completion callbacks and async loads run.
extension PaintedTransition on WidgetTester {
  Future<void> pumpRouteFrames() async {
    await pump();
    for (var i = 0; i < 6; i++) {
      await pump(const Duration(milliseconds: 80));
    }
  }
}
