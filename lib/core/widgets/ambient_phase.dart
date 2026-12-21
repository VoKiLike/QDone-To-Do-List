import 'package:flutter/material.dart';

/// Ambient motion never rebuilds the interface. Synchronise only painter invalidation to the display,
/// and stop in inactive branches, covered routes, the background or Reduce Motion.
class AmbientLayer extends StatefulWidget {
  const AmbientLayer({
    super.key,
    required this.builder,
    this.period = const Duration(seconds: 12),
  });
  final Widget Function(BuildContext, ValueNotifier<double>) builder;
  final Duration period;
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
  void _tick() => _phase.value = _clock.value;
  bool _enabled = false;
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
        (_lifecycle != null && _lifecycle != AppLifecycleState.resumed)) {
      if (_clock.isAnimating) _clock.stop();
      return;
    }
    if (!_clock.isAnimating) _clock.repeat(period: widget.period);
  }

  @override
  void didUpdateWidget(AmbientLayer old) {
    super.didUpdateWidget(old);
    if (widget.period != old.period && _clock.isAnimating) {
      _clock.repeat(period: widget.period);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _phase);
}
