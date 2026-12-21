import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/utils/task_visual_tokens.dart';

void main() {
  test('due time does not make a task overdue during its calendar day', () {
    final task = _task();
    final lateSameDay = DateTime(2026, 6, 11, 23, 59, 59);

    expect(task.isOverdueAt(lateSameDay), isFalse);
    expect(task.effectiveStatus(lateSameDay).status, TaskStatus.active);
    expect(TaskVisualTokens.statusOf(task, lateSameDay), TaskStatus.active);
  });

  test('task becomes overdue exactly at the next local midnight', () {
    final task = _task();
    final midnight = DateTime(2026, 6, 12);

    expect(task.overdueAt, midnight);
    expect(task.isOverdueAt(midnight), isTrue);
    expect(task.effectiveStatus(midnight).status, TaskStatus.overdue);
    expect(TaskVisualTokens.statusOf(task, midnight), TaskStatus.overdue);
  });

  test('completed task never becomes overdue', () {
    final task = _task().copyWith(
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 6, 11, 23, 59),
    );

    expect(task.isOverdueAt(DateTime(2026, 6, 12)), isFalse);
    expect(
      task.effectiveStatus(DateTime(2026, 6, 12)).status,
      TaskStatus.completed,
    );
  });
}

Task _task() {
  return Task(
    id: 'day-boundary',
    title: 'Day boundary',
    createdAt: DateTime(2026, 6, 1),
    dueDate: DateTime(2026, 6, 11),
    dueTime: const TimeOfDay(hour: 8, minute: 0),
    category: const TaskCategory(
      id: 'personal',
      name: 'Личное',
      colorValue: 0xFF8B5CF6,
    ),
  );
}
