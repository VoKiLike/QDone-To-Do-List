import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

/// QDone's task-list marks use the same 24-unit grid and rounded 1.8-unit pen.
/// The silhouettes are distinct at small sizes, even without the theme color.
enum TaskGlyph {
  current,
  overdue,
  completed,
  archive,
  upcoming,
  chevron,
  expand;

  static TaskGlyph forStatus(TaskStatus status) => switch (status) {
    TaskStatus.active => current,
    TaskStatus.overdue => overdue,
    TaskStatus.completed => completed,
    TaskStatus.archived => archive,
  };
}

class TaskGlyphIcon extends StatelessWidget {
  const TaskGlyphIcon(
    this.glyph, {
    super.key,
    required this.color,
    this.size = 24,
  });

  final TaskGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: context.isClassicQDone
          ? Icon(
              switch (glyph) {
                TaskGlyph.current => Icons.radio_button_checked_rounded,
                TaskGlyph.overdue => Icons.error_outline_rounded,
                TaskGlyph.completed => Icons.check_circle_outline_rounded,
                TaskGlyph.archive => Icons.archive_outlined,
                TaskGlyph.upcoming => Icons.schedule_rounded,
                TaskGlyph.chevron => Icons.keyboard_arrow_down_rounded,
                TaskGlyph.expand => Icons.center_focus_strong_rounded,
              },
              color: color,
              size: size,
            )
          : CustomPaint(painter: _TaskGlyphPainter(glyph, color)),
    ),
  );
}

class _TaskGlyphPainter extends CustomPainter {
  const _TaskGlyphPainter(this.glyph, this.color);
  final TaskGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final solid = Paint()..color = color;
    void polygon(List<Offset> points) {
      canvas.drawPath(Path()..addPolygon(points, false), stroke);
    }

    switch (glyph) {
      case TaskGlyph.current:
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 8.1),
          -.38,
          math.pi * 2 - 1.48,
          false,
          stroke,
        );
        canvas.drawCircle(const Offset(12, 12), 1.7, solid);
      case TaskGlyph.overdue:
        final outline = Path()
          ..moveTo(10.85, 3.92)
          ..quadraticBezierTo(12, 2.77, 13.15, 3.92)
          ..lineTo(20.08, 10.85)
          ..quadraticBezierTo(21.23, 12, 20.08, 13.15)
          ..lineTo(13.15, 20.08)
          ..quadraticBezierTo(12, 21.23, 10.85, 20.08)
          ..lineTo(3.92, 13.15)
          ..quadraticBezierTo(2.77, 12, 3.92, 10.85)
          ..close();
        canvas.drawPath(outline, stroke);
        canvas.drawLine(
          const Offset(12, 8.15),
          const Offset(12, 12.35),
          stroke,
        );
        canvas.drawCircle(const Offset(12, 15.65), 1.05, solid);
      case TaskGlyph.completed:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(4.1, 4.1, 19.9, 19.9),
            const Radius.circular(4.25),
          ),
          stroke,
        );
        polygon(const [
          Offset(7.85, 12.15),
          Offset(10.55, 14.85),
          Offset(16.3, 9.05),
        ]);
      case TaskGlyph.archive:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.9, 5.0, 20.1, 9.35),
            const Radius.circular(1.6),
          ),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(5.35, 9.8)
            ..lineTo(5.35, 17.45)
            ..quadraticBezierTo(5.35, 19.15, 7.05, 19.15)
            ..lineTo(16.95, 19.15)
            ..quadraticBezierTo(18.65, 19.15, 18.65, 17.45)
            ..lineTo(18.65, 9.8),
          stroke,
        );
        canvas.drawLine(
          const Offset(10.0, 13.3),
          const Offset(14.0, 13.3),
          stroke,
        );
      case TaskGlyph.upcoming:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(4.1, 5.6, 19.9, 19.6),
            const Radius.circular(3.1),
          ),
          stroke,
        );
        canvas.drawLine(const Offset(8.7, 3.9), const Offset(8.7, 7.5), stroke);
        canvas.drawLine(
          const Offset(15.3, 3.9),
          const Offset(15.3, 7.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(4.35, 10.0),
          const Offset(19.65, 10.0),
          stroke,
        );
        canvas.drawCircle(const Offset(12, 14.7), 1.4, solid);
      case TaskGlyph.chevron:
        polygon(const [Offset(6.6, 9.5), Offset(12, 14.6), Offset(17.4, 9.5)]);
      case TaskGlyph.expand:
        polygon(const [
          Offset(9.4, 5.25),
          Offset(5.25, 5.25),
          Offset(5.25, 9.4),
        ]);
        polygon(const [
          Offset(14.6, 18.75),
          Offset(18.75, 18.75),
          Offset(18.75, 14.6),
        ]);
        canvas.drawLine(
          const Offset(8.85, 15.15),
          const Offset(15.15, 8.85),
          stroke,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TaskGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
