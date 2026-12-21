import 'dart:async';
import 'dart:developer' as dev;
import 'dart:ui' show FramePhase, FrameTiming;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Opt-in, local profile run only. Emits individual switch samples with
/// UI/raster p95, misses against the actual display refresh rate and cold/warm.
class NavigationProbe {
  static const _enabled = bool.fromEnvironment('QDONE_NAV_PROFILE');
  static Timer? _timer;
  static int _from = 0, _to = 0, _frameStart = 0;
  static final _visited = <int>{};
  static final _frames = <FrameTiming>[];
  static void begin(int from, int to) {
    if (!kProfileMode || !_enabled || from == to) return;
    if (_timer != null) _finish();
    _from = from;
    _to = to;
    _visited.add(from);
    _frameStart = dev.Timeline.now;
    SchedulerBinding.instance.addTimingsCallback(_take);
    _timer = Timer(const Duration(milliseconds: 1000), _finish);
  }

  static void _take(List<FrameTiming> batch) {
    _frames.addAll(
      batch.where(
        (f) => f.timestampInMicroseconds(FramePhase.vsyncStart) >= _frameStart,
      ),
    );
  }

  static void _finish() {
    _timer?.cancel();
    _timer = null;
    SchedulerBinding.instance.removeTimingsCallback(_take);
    final build = _frames.map((x) => x.buildDuration.inMicroseconds).toList()
      ..sort();
    final raster = _frames.map((x) => x.rasterDuration.inMicroseconds).toList()
      ..sort();
    final views = SchedulerBinding.instance.platformDispatcher.views;
    final hz = views.isEmpty ? 60.0 : views.first.display.refreshRate;
    final budget = 1000000 / (hz > 0 ? hz : 60);
    final i = build.isEmpty ? 0 : ((build.length * .95).ceil() - 1);
    final warm = !_visited.add(_to);
    dev.log(
      'tab=$_from->$_to warm=$warm n=${build.length} ui_p95_us=${build.isEmpty ? 0 : build[i]} '
      'raster_p95_us=${raster.isEmpty ? 0 : raster[i]} budget_us=${budget.round()} '
      'over_budget=${_frames.where((x) => x.buildDuration.inMicroseconds > budget || x.rasterDuration.inMicroseconds > budget).length}',
      name: 'QDone.nav',
    );
    _frames.clear();
  }
}
