import 'package:flutter/material.dart';

class QDoneScrollCoordinator {
  QDoneScrollCoordinator._();

  static final QDoneScrollCoordinator instance = QDoneScrollCoordinator._();

  final Map<int, ScrollController> _controllers = <int, ScrollController>{};

  void attach(int index, ScrollController controller) {
    _controllers[index] = controller;
  }

  void detach(int index, ScrollController controller) {
    if (identical(_controllers[index], controller)) {
      _controllers.remove(index);
    }
  }

  Future<void> scrollToTop(int index, {required bool reduceMotion}) async {
    final controller = _controllers[index];
    if (controller == null || !controller.hasClients) {
      return;
    }
    final target = controller.position.minScrollExtent;
    if (reduceMotion) {
      controller.jumpTo(target);
      return;
    }
    await controller.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }
}
