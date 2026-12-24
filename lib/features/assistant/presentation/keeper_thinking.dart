import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';

class KeeperThinkingIndicator extends StatelessWidget {
  const KeeperThinkingIndicator({
    super.key,
    this.style = KeeperMotionStyle.qbix,
    this.animate = true,
    this.size = 38,
  });
  final KeeperMotionStyle style;
  final bool animate;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Кипер готовит ответ',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: RepaintBoundary(
        child: TickerMode(
          enabled: animate && TickerMode.of(context),
          child: AmbientLayer(
            key: ValueKey(style),
            decorativePaintHz: 60,
            period: const Duration(milliseconds: 2520),
            builder: (_, phase) => CustomPaint(
              key: ValueKey('keeper-motion-${style.name}'),
              painter: _KeeperInk(
                phase,
                style,
                AppColors.primaryFor(context),
                AppColors.secondaryFor(context),
                AppColors.foreground(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class KeeperMotionChooser extends ConsumerStatefulWidget {
  const KeeperMotionChooser({super.key});
  @override
  ConsumerState<KeeperMotionChooser> createState() => _Chooser();
}

class _Chooser extends ConsumerState<KeeperMotionChooser> {
  Timer? _timer;
  bool _playing = false;
  int _playCount = 0;
  bool get _still =>
      MediaQuery.disableAnimationsOf(context) ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .reduceMotion;
  void _preview() {
    _timer?.cancel();
    if (_still) {
      if (_playing) setState(() => _playing = false);
      return;
    }
    setState(() {
      _playing = true;
      _playCount++;
    });
    _timer = Timer(const Duration(milliseconds: 2520), () {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(
      settingsControllerProvider.select(
        (s) => s.valueOrNull?.keeperMotionStyle ?? KeeperMotionStyle.qbix,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: KeeperThinkingIndicator(
                key: ValueKey(_playCount),
                style: selected,
                animate: _playing,
                size: 44,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Анимация ответа',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: _still
                  ? 'Анимации отключены в системе'
                  : 'Посмотреть анимацию',
              onPressed: _still ? null : _preview,
              icon: const Icon(Icons.replay_rounded),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in KeeperMotionStyle.values)
              ChoiceChip(
                label: Text(m.label),
                selected: m == selected,
                color: qDoneChoiceInk(context),
                onSelected: (_) {
                  unawaited(
                    ref
                        .read(settingsControllerProvider.notifier)
                        .setKeeperMotionStyle(m),
                  );
                  _preview();
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _KeeperInk extends CustomPainter {
  _KeeperInk(this.phase, this.style, this.ink, this.accent, this.fg)
    : super(repaint: phase);
  final ValueNotifier<double> phase;
  final KeeperMotionStyle style;
  final Color ink, accent, fg;
  final _paint = Paint()..strokeCap = StrokeCap.round;
  final _smoke = Path();
  ui.Shader? _orb;
  final _vertices = List<Offset>.filled(8, Offset.zero);
  final _z = List<double>.filled(8, 0);
  static const _edges = [
    (0, 1),
    (1, 3),
    (3, 2),
    (2, 0),
    (4, 5),
    (5, 7),
    (7, 6),
    (6, 4),
    (0, 4),
    (1, 5),
    (2, 6),
    (3, 7),
  ];
  static const _route = [
    0,
    1,
    3,
    2,
    6,
    7,
    5,
    4,
    0,
  ]; // continuous closed edge tour
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 40);
    final t = phase.value;
    switch (style) {
      case KeeperMotionStyle.qbix:
        _cube(canvas, t);
      case KeeperMotionStyle.specter:
        _specter(canvas, t);
      case KeeperMotionStyle.dots:
        _paint.style = PaintingStyle.fill;
        for (var i = 0; i < 3; i++) {
          final lift = .5 + .5 * math.sin(4 * math.pi * t - i * 1.1);
          canvas.drawCircle(
            Offset((i - 1) * 9.0, 1 - 4 * lift),
            2.4 + lift,
            _paint..color = ink.withValues(alpha: .44 + .55 * lift),
          );
        }
    }
    canvas.restore();
  }

  void _cube(Canvas c, double t) {
    final beat = t * 4, step = beat.floor();
    final travel = ((beat - step) / .60).clamp(0.0, 1.0),
        eased = travel * travel * (3 - 2 * travel);
    final yaw = .62 + (step + eased) * math.pi / 2,
        tilt = .48 + .11 * math.sin(t * math.pi * 2);
    final cy = math.cos(yaw),
        sy = math.sin(yaw),
        cx = math.cos(tilt),
        sx = math.sin(tilt);
    for (var i = 0; i < 8; i++) {
      final x = (i & 1) != 0 ? 1 : -1,
          y = (i & 2) != 0 ? 1 : -1,
          z = (i & 4) != 0 ? 1 : -1;
      final dz = z * cy - x * sy,
          dep = dz * cx + y * sx,
          k = 9.6 / (1 - dep * .08);
      _z[i] = dep;
      _vertices[i] = Offset((x * cy + z * sy) * k, (y * cx - dz * sx) * k);
    }
    _paint.style = PaintingStyle.stroke;
    for (final (a, b) in _edges) {
      final near = _z[a] + _z[b] >= 0;
      c.drawLine(
        _vertices[a],
        _vertices[b],
        _paint
          ..strokeWidth = near ? 1.45 : .80
          ..color = ink.withValues(alpha: near ? .85 : .30),
      );
    }
    _paint.style = PaintingStyle.fill;
    for (var i = 6; i >= 0; i--) {
      final d = (t * 16 - i * .12) % 8,
          e = d.floor(),
          a = _route[e],
          b = _route[e + 1];
      final pos = Offset.lerp(_vertices[a], _vertices[b], d - e)!,
          vis = _z[a] + _z[b] < 0 ? 0.7 : 1.0;
      c.drawCircle(
        pos,
        1.62 - .12 * i,
        _paint
          ..color = (i == 0 ? fg : accent).withValues(
            alpha: vis * (1 - i * .1),
          ),
      );
    }
  }

  void _specter(Canvas c, double t) {
    _paint
      ..style = PaintingStyle.fill
      ..color = Colors.white;
    _orb ??= ui.Gradient.radial(
      const Offset(-2.2, -2.8),
      13.5,
      [
        fg.withValues(alpha: .93),
        accent.withValues(alpha: .76),
        ink.withValues(alpha: .28),
        ink.withValues(alpha: 0),
      ],
      const [0, .28, .71, 1],
    );
    c.drawCircle(Offset.zero, 15, _paint..shader = _orb);
    _paint
      ..shader = null
      ..style = PaintingStyle.stroke;
    for (var j = 0; j < 5; j++) {
      _smoke.reset();
      final angle = 2 * math.pi * t + j * 1.25;
      for (var i = 0; i <= 24; i++) {
        final u = i / 24,
            a = angle + u * 3.8,
            r = 9 + 3.1 * math.sin(2 * a - angle) + u * 4.4;
        final x = math.cos(a) * r,
            y = math.sin(a) * r * .81 - 1.1 * math.sin(3 * a);
        if (i == 0) {
          _smoke.moveTo(x, y);
        } else {
          _smoke.lineTo(x, y);
        }
      }
      c.drawPath(
        _smoke,
        _paint
          ..strokeWidth = 1.5 - j * .18
          ..color = (j.isEven ? accent : ink).withValues(alpha: .55 - .06 * j),
      );
    }
  }

  @override
  bool shouldRepaint(_KeeperInk old) =>
      old.phase != phase ||
      old.style != style ||
      old.ink != ink ||
      old.accent != accent ||
      old.fg != fg;
}
