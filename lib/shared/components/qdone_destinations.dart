import 'package:flutter/material.dart';

/// Branch order is shared by the router, every dock and the side panel.
/// Stable paths, rather than a dock index, are used for external links.
enum QDoneDestination {
  calendar('/calendar', 'Календарь', Icons.calendar_month_rounded),
  tasks('/tasks', 'Задачи', Icons.check_circle_rounded),
  assistant('/assistant', 'Помощник', Icons.chat_bubble_outline_rounded),
  menu('/menu', 'Меню', Icons.tune_rounded);

  const QDoneDestination(this.location, this.label, this.icon);
  final String location;
  final String label;
  final IconData icon;
}
