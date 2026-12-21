import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/startup/presentation/qdone_startup_visual.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

class QDoneStartupGate extends ConsumerStatefulWidget {
  const QDoneStartupGate({super.key, required this.child, this.onReleased});

  final Widget child;
  final VoidCallback? onReleased;

  @override
  ConsumerState<QDoneStartupGate> createState() => _QDoneStartupGateState();
}

class _QDoneStartupGateState extends ConsumerState<QDoneStartupGate>
    with SingleTickerProviderStateMixin {
  static const _minimumDuration = Duration(seconds: 5);
  static const _maximumNormalDuration = Duration(seconds: 7);

  late final AnimationController _brandController;
  late final Animation<double> _brandOpacity;
  late final Animation<double> _brandScale;
  late final Animation<double> _backgroundScale;
  late final Timer _minimumTimer;
  late final Timer _maximumTimer;
  bool _minimumElapsed = false;
  bool _maximumElapsed = false;
  bool _released = false;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
    _trace('startup shown');
    _brandController = AnimationController(
      vsync: this,
      duration: _maximumNormalDuration,
    )..forward();
    final curve = CurvedAnimation(
      parent: _brandController,
      curve: const Interval(0, 0.22, curve: Curves.easeOutCubic),
    );
    _brandOpacity = Tween<double>(begin: 0, end: 1).animate(curve);
    _brandScale = Tween<double>(begin: 0.94, end: 1).animate(curve);
    _backgroundScale = Tween<double>(begin: 1, end: 1.075).animate(
      CurvedAnimation(parent: _brandController, curve: Curves.easeInOutSine),
    );
    _minimumTimer = Timer(_minimumDuration, () {
      if (!mounted) {
        return;
      }
      setState(() => _minimumElapsed = true);
    });
    _maximumTimer = Timer(_maximumNormalDuration, () {
      if (!mounted) {
        return;
      }
      setState(() => _maximumElapsed = true);
    });
  }

  @override
  void dispose() {
    _brandController.dispose();
    _minimumTimer.cancel();
    _maximumTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settingsState = ref.watch(settingsControllerProvider);
    final tasksState = ref.watch(tasksControllerProvider);

    _releaseAfterBuildIfReady(settingsState, tasksState);

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        widget.child,
        if (!_removed)
          IgnorePointer(
            ignoring: _released,
            child: AnimatedOpacity(
              opacity: _released ? 0 : 1,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              onEnd: () {
                if (mounted && _released && !_removed) {
                  setState(() => _removed = true);
                }
              },
              child: _QDoneBrandSplash(
                settings: settingsState.valueOrNull ?? const UserSettings(),
                opacity: _brandOpacity,
                scale: _brandScale,
                backgroundScale: _backgroundScale,
              ),
            ),
          ),
      ],
    );
  }

  void _releaseAfterBuildIfReady(
    AsyncValue<UserSettings> settingsState,
    AsyncValue<TasksFeedState> tasksState,
  ) {
    if (_released || !_minimumElapsed) {
      return;
    }
    final settingsReady = settingsState.hasValue || settingsState.hasError;
    final tasksReady =
        tasksState.hasValue || tasksState.hasError || _maximumElapsed;
    if (!settingsReady || !tasksReady) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _released) {
        return;
      }
      _trace('startup hidden');
      setState(() => _released = true);
      widget.onReleased?.call();
    });
  }
}

class _QDoneBrandSplash extends StatelessWidget {
  const _QDoneBrandSplash({
    required this.settings,
    required this.opacity,
    required this.scale,
    required this.backgroundScale,
  });

  final UserSettings settings;
  final Animation<double> opacity;
  final Animation<double> scale;
  final Animation<double> backgroundScale;

  @override
  Widget build(BuildContext context) {
    final customPath = settings.startupUseCustomBackground
        ? settings.selectedStartupBackgroundPath
        : null;
    return QDoneStartupVisual(
      customBackgroundPath: customPath,
      contentOpacity: opacity,
      contentScale: scale,
      backgroundScale: backgroundScale,
    );
  }
}

void _trace(String name) {
  if (kDebugMode || kProfileMode) {
    developer.Timeline.instantSync('qdone.$name');
  }
}
