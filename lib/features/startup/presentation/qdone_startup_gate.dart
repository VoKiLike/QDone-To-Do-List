import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_fonts.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:qdone/features/startup/domain/startup_composition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

class QDoneStartupGate extends ConsumerWidget {
  const QDoneStartupGate({super.key, required this.child, this.onReleased});
  final Widget child;
  final VoidCallback? onReleased;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final tasksReady = ref.watch(
      tasksControllerProvider.select((s) => s.hasValue || s.hasError),
    );
    final saved = settings.valueOrNull;
    final photo = startupPhoto(
      context,
      saved?.startupUseCustomBackground == true
          ? saved?.selectedStartupBackgroundPath
          : null,
    );
    return QDoneStartupSurface(
      ready: (settings.hasValue || settings.hasError) && tasksReady,
      photo: photo,
      composition:
          saved?.framingFor(saved.selectedStartupBackgroundPath) ??
          const StartupComposition(),
      onReleased: onReleased,
      child: child,
    );
  }
}

/// The ordinary path has no minimum wait. The four seconds belong to a real,
/// decoded photo, not to disk or database I/O. Home stays mounted underneath.
class QDoneStartupSurface extends StatefulWidget {
  const QDoneStartupSurface({
    super.key,
    required this.ready,
    required this.child,
    this.photo,
    this.composition = const StartupComposition(),
    this.onReleased,
  });
  final bool ready;
  final Widget child;
  final ImageProvider? photo;
  final StartupComposition composition;
  final VoidCallback? onReleased;

  @override
  State<QDoneStartupSurface> createState() => _QDoneStartupSurfaceState();
}

class _QDoneStartupSurfaceState extends State<QDoneStartupSurface> {
  static const _hold = Duration(seconds: 4);
  static const _decodeBudget = Duration(milliseconds: 1200);
  static const _startupBudget = Duration(seconds: 7);
  late final Timer _watchdog;
  Timer? _photoTimer;
  bool _frameSeen = false;
  bool _photoDone = false;
  bool _released = false;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
    _trace('startup shown');
    _watchdog = Timer(_startupBudget, _finish);
    _resetPhoto();
  }

  @override
  void didUpdateWidget(QDoneStartupSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_released && oldWidget.photo != widget.photo) _resetPhoto();
  }

  void _resetPhoto() {
    _photoTimer?.cancel();
    _frameSeen = false;
    _photoDone = widget.photo == null;
    if (!_photoDone) _photoTimer = Timer(_decodeBudget, _endPhoto);
  }

  void _frame(ImageProvider? expected) {
    if (!mounted ||
        _released ||
        _photoDone ||
        _frameSeen ||
        widget.photo != expected) {
      return;
    }
    _photoTimer?.cancel();
    setState(() => _frameSeen = true);
    _photoTimer = Timer(_hold, _endPhoto);
  }

  void _endPhoto() {
    if (!mounted || _released || _photoDone) return;
    _photoTimer?.cancel();
    setState(() => _photoDone = true);
    if (widget.ready) _finish();
  }

  void _finish() {
    if (!mounted || _released) return;
    _watchdog.cancel();
    _photoTimer?.cancel();
    _trace('startup hidden');
    final instant = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _released = true;
      _removed = instant;
    });
    widget.onReleased?.call();
  }

  @override
  void dispose() {
    _watchdog.cancel();
    _photoTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_released && _photoDone && widget.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.ready && _photoDone) _finish();
      });
    }
    final photo = widget.photo;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: !_released,
          child: IgnorePointer(
            ignoring: !_released,
            // Home stays mounted and can load its data, but its ambient
            // painters must not tick underneath an opaque custom photo.
            child: TickerMode(enabled: _released, child: widget.child),
          ),
        ),
        if (!_removed)
          IgnorePointer(
            ignoring: _released,
            child: AnimatedOpacity(
              opacity: _released ? 0 : 1,
              duration: const Duration(milliseconds: 140),
              onEnd: () {
                if (mounted && _released) setState(() => _removed = true);
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Semantics(
                    label: 'QDone',
                    image: true,
                    child: StartupArtwork(
                      photo: !_photoDone || _frameSeen ? photo : null,
                      composition: widget.composition,
                      animate: true,
                      onPhotoFrame: () => _frame(photo),
                      onPhotoError: () {
                        if (photo == widget.photo) _endPhoto();
                      },
                    ),
                  ),
                  if (_frameSeen && !_photoDone)
                    SafeArea(
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: _PhotoSkip(onPressed: _endPhoto),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Keep the photo in focus. Only the small caption is painted, while the
/// transparent 48 dp target around it stays accessible by touch or keyboard.
class _PhotoSkip extends StatelessWidget {
  const _PhotoSkip({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Пропустить',
    onTap: onPressed,
    excludeSemantics: true,
    child: QDoneTapFeedback(
      key: const ValueKey('startup-skip-target'),
      onTap: onPressed,
      borderRadius: BorderRadius.circular(9),
      focusColor: Colors.white,
      builder: (context, pressed) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: AnimatedContainer(
            key: const ValueKey('startup-skip-caption'),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 100),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: pressed || MediaQuery.highContrastOf(context)
                  ? const Color(0xE518191B)
                  : startupCaptionBacking,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Пропустить',
              style: TextStyle(
                inherit: false,
                fontFamily: AppFonts.text,
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void _trace(String name) {
  if (kDebugMode || kProfileMode) developer.Timeline.instantSync('qdone.$name');
}
