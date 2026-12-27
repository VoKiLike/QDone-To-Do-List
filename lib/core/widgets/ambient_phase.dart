import 'package:flutter/material.dart';

/// Ambient motion never rebuilds the interface. Synchronise only painter invalidation to the display,
/// and stop in inactive branches, covered routes, the background or Reduce Motion.
class AmbientLayer extends StatefulWidget {
  const AmbientLayer({
    super.key,
    required this.builder,
    this.period = const Duration(seconds: 12),
    this.trackViewport = false,
    this.decorativePaintHz,
  }) : assert(decorativePaintHz == null || decorativePaintHz > 0);
  final Widget Function(BuildContext, ValueNotifier<double>) builder;
  final Duration period;

  /// Dashboard cards can stay alive in a sliver cache after scrolling away.
  /// Avoid animating them there. Unscrolled page backgrounds need no observer.
  final bool trackViewport;

  /// Optional sampling budget for slow background paint only. No timer is
  /// started and the clock itself remains vsync-driven. Interactive animations
  /// and the day-plan dial leave this unset.
  final int? decorativePaintHz;
  @override
  State<AmbientLayer> createState() => _AmbientLayerState();
}

class _AmbientLayerState extends State<AmbientLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _phase = ValueNotifier<double>(0);
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: widget.period,
  )..addListener(_tick);
  int _lastSample = -1;
  void _tick() {
    final hz = widget.decorativePaintHz;
    if (hz != null) {
      final micros = _clock.lastElapsedDuration?.inMicroseconds ?? 0;
      // Allow half a millisecond of vsync timestamp jitter at a boundary
      // to avoid needlessly alternating short and long paint intervals.
      final sample = (micros + 500) * hz ~/ Duration.microsecondsPerSecond;
      if (_lastSample == sample) return;
      _lastSample = sample;
    }
    // Sample the original clock rather than accumulating fractional progress;
    // a late display frame must not slow or catch up the art in a burst.
    _phase.value = _clock.value;
  }

  bool _enabled = false;
  ScrollableState? _scrollable;
  ScrollPosition? _position;
  bool _inViewport = true;
  bool _queued = false;

  void _watchViewport() {
    final scroll = widget.trackViewport ? Scrollable.maybeOf(context) : null;
    final next = scroll?.position;
    if (_position != next) {
      _position?.removeListener(_queueVisibility);
      _position = next;
      _position?.addListener(_queueVisibility);
    }
    _scrollable = scroll;
    if (scroll != null) {
      _queueVisibility();
    } else {
      _inViewport = true;
    }
  }

  void _queueVisibility() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || _scrollable == null) return;
      final ancestor = _scrollable!.context.findRenderObject();
      final box = context.findRenderObject();
      if (ancestor is! RenderBox ||
          box is! RenderBox ||
          !ancestor.attached ||
          !box.attached ||
          !ancestor.hasSize ||
          !box.hasSize) {
        return;
      }
      // Compare in viewport-local coordinates. No global screen assumptions;
      // dock insets and split-screen views have their own bounds.
      final origin = box.localToGlobal(Offset.zero, ancestor: ancestor);
      final visible = (Offset.zero & ancestor.size).overlaps(origin & box.size);
      if (visible == _inViewport) return;
      _inViewport = visible;
      _sync();
    });
  }

  AppLifecycleState? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchViewport();
    _enabled =
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        !WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  void _sync() {
    if (!_enabled ||
        !_inViewport ||
        (_lifecycle != null && _lifecycle != AppLifecycleState.resumed)) {
      if (_clock.isAnimating) _clock.stop();
      _lastSample = -1;
      return;
    }
    if (!_clock.isAnimating) _clock.repeat(period: widget.period);
  }

  @override
  void didUpdateWidget(AmbientLayer old) {
    super.didUpdateWidget(old);
    if (widget.decorativePaintHz != old.decorativePaintHz) _lastSample = -1;
    if (old.trackViewport != widget.trackViewport) {
      _watchViewport();
      _sync();
    }
    if (widget.period != old.period && _clock.isAnimating) {
      _clock.repeat(period: widget.period);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _position?.removeListener(_queueVisibility);
    _clock.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _phase);
}
