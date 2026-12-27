import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/features/startup/domain/startup_composition.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';

/// The picker/route returns a recipe; only the caller's Save persists it.
Future<StartupComposition?> editStartupPhoto(
  BuildContext context,
  String path,
  StartupComposition initial,
) {
  final photo = startupPhoto(context, path);
  if (photo == null) return Future.value();
  return Navigator.of(context, rootNavigator: true).push<StartupComposition>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => StartupPhotoEditor(photo: photo, initial: initial),
    ),
  );
}

/// Geometry used by both one- and two-finger gestures. Keep the image point
/// under the fingers invariant until the source bounds hit the frame.
StartupComposition cropAfterGesture({
  required StartupComposition start,
  required Size view,
  required Size source,
  required Offset origin,
  required Offset now,
  required double scale,
}) {
  if (source.isEmpty || view.isEmpty) return start;
  final cover = math.max(
    view.width / source.width,
    view.height / source.height,
  );
  final zoom = (start.zoom * scale).clamp(1.0, StartupComposition.maxZoom);
  final ratio = zoom / start.zoom;
  double axis(double f, double src, double vp, double a, double b) {
    final oldRange = math.max(0.0, src * cover * start.zoom - vp);
    final range = math.max(0.0, src * cover * zoom - vp);
    return range < .001 ? f : ((a + oldRange * f) * ratio - b) / range;
  }

  return start.copyWith(
    zoom: zoom,
    x: axis(start.x, source.width, view.width, origin.dx, now.dx),
    y: axis(start.y, source.height, view.height, origin.dy, now.dy),
  );
}

class StartupPhotoEditor extends StatefulWidget {
  const StartupPhotoEditor({
    super.key,
    required this.photo,
    this.initial = const StartupComposition(),
  });
  final ImageProvider photo;
  final StartupComposition initial;
  @override
  State<StartupPhotoEditor> createState() => _StartupPhotoEditorState();
}

class _StartupPhotoEditorState extends State<StartupPhotoEditor> {
  late StartupComposition _frame = widget.initial;
  late final TextEditingController _text = TextEditingController(
    text: _frame.phrase,
  );
  late bool _addPhrase = _frame.phrase.isNotEmpty;
  Size? _source;
  bool _decodeFailed = false;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, sync) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (mounted && _source != size) {
        setState(() {
          _source = size;
          _decodeFailed = false;
        });
      }
    },
    onError: (Object error, StackTrace? stack) {
      if (mounted) {
        setState(() {
          _source = null;
          _decodeFailed = true;
        });
      }
    },
  );
  final Map<int, Offset> _pointers = {};
  Offset _origin = Offset.zero;
  double _span = 0;
  StartupComposition? _start;
  (Offset, double) get _contact {
    if (_pointers.isEmpty) return (Offset.zero, 0);
    final first = _pointers.values.first;
    if (_pointers.length == 1) return (first, 0);
    final second = _pointers.values.elementAt(1);
    return ((first + second) / 2, (first - second).distance);
  }

  void _rebase() {
    final (point, distance) = _contact;
    _origin = point;
    _span = distance;
    _start = _pointers.isEmpty ? null : _frame;
  }

  void _move(PointerMoveEvent e, Size view) {
    final source = _source, start = _start;
    if (!_pointers.containsKey(e.pointer) || source == null || start == null) {
      return;
    }
    _pointers[e.pointer] = e.localPosition;
    final (point, span) = _contact;
    _change(
      cropAfterGesture(
        start: start,
        view: view,
        source: source,
        origin: _origin,
        now: point,
        scale: _span < 1 ? 1 : span / _span,
      ),
    );
  }

  void _remove(PointerEvent e) {
    _pointers.remove(e.pointer);
    _rebase();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(StartupPhotoEditor old) {
    super.didUpdateWidget(old);
    if (old.photo != widget.photo) _resolve();
  }

  void _resolve() {
    final stream = widget.photo.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _source = null;
    _decodeFailed = false;
    _stream = stream;
    _stream!.addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _text.dispose();
    super.dispose();
  }

  void _change(StartupComposition v) => setState(() => _frame = v);
  void _save() {
    final value = _frame.copyWith(phrase: _addPhrase ? _text.text.trim() : '');
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final available = math.max(1.0, screen.width - pad.horizontal - 32);
    final ratio = screen.width / screen.height;
    final w = math.min(available, math.min(screen.height * .48, 410.0) * ratio);
    final h = w / ratio;
    final view = Size(w, h);
    return Scaffold(
      body: SafeArea(
        top: false,
        child: QDoneRouteMasthead(
          header: QDoneRouteHeading(
            'Экран запуска',
            sidebar: false,
            leading: IconButton(
              tooltip: 'Отменить',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              TextButton(
                key: const Key('startup-editor-save'),
                onPressed: _source != null ? _save : null,
                child: const Text('Готово'),
              ),
            ],
          ),
          body: (context, top) => ListView(
            padding: EdgeInsets.fromLTRB(16, top + 12, 16, 24),
            children: [
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: w,
                    height: h,
                    // Reserve gestures only over the visible crop. Otherwise the
                    // outer settings ListView can take the first vertical drag,
                    // and the standard scale recognizer drops motion before slop.
                    child: RawGestureDetector(
                      key: const Key('startup-editor-frame'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      gestures: {
                        EagerGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              EagerGestureRecognizer
                            >(EagerGestureRecognizer.new, (_) {}),
                      },
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) {
                          _pointers[e.pointer] = e.localPosition;
                          _rebase();
                        },
                        onPointerMove: (e) => _move(e, view),
                        onPointerUp: _remove,
                        onPointerCancel: _remove,
                        child: Semantics(
                          image: true,
                          label: 'Предпросмотр экрана запуска',
                          child: StartupArtwork(
                            photo: widget.photo,
                            composition: _frame.copyWith(
                              phrase: _addPhrase ? _text.text : '',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_decodeFailed)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Не удалось открыть фото. Вернитесь и выберите другое изображение.',
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                'Перемещайте фото одним пальцем. Двумя пальцами можно приблизить нужный фрагмент.',
                textAlign: TextAlign.center,
              ),
              Row(
                children: [
                  const Icon(Icons.zoom_out_rounded),
                  Expanded(
                    child: Slider(
                      semanticFormatterCallback: (v) =>
                          '${(v * 100).round()} процентов',
                      value: _frame.zoom,
                      min: 1,
                      max: StartupComposition.maxZoom,
                      label: '${(_frame.zoom * 100).round()}%',
                      onChanged: (v) => _change(_frame.copyWith(zoom: v)),
                    ),
                  ),
                  Semantics(
                    label: 'Масштаб',
                    child: Text('${(_frame.zoom * 100).round()}%'),
                  ),
                ],
              ),
              ExpansionTile(
                title: const Text('Точная настройка кадра'),
                children: [
                  for (final isX in [true, false])
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(isX ? 'По горизонтали' : 'По вертикали'),
                        ),
                        Expanded(
                          flex: 3,
                          child: Slider(
                            value: isX ? _frame.x : _frame.y,
                            onChanged: (v) => _change(
                              isX
                                  ? _frame.copyWith(x: v)
                                  : _frame.copyWith(y: v),
                            ),
                          ),
                        ),
                      ],
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.center_focus_strong_outlined),
                    label: const Text('Вернуть исходный кадр'),
                    onPressed: () =>
                        _change(_frame.copyWith(x: .5, y: .5, zoom: 1)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_addPhrase)
                Align(
                  alignment: Alignment.centerLeft,
                  child: QDoneActionKey(
                    label: 'Добавить мотивационную надпись',
                    icon: Icons.format_quote_rounded,
                    onPressed: () => setState(() => _addPhrase = true),
                  ),
                )
              else ...[
                TextField(
                  controller: _text,
                  maxLength: StartupComposition.maxLetters,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Ваша надпись',
                    hintText: 'Например: Начни с малого',
                  ),
                  onChanged: (v) => _change(_frame.copyWith(phrase: v)),
                ),
                const SizedBox(height: 8),
                const Text('Шрифт'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final font in StartupFont.values)
                      ChoiceChip(
                        label: Text(
                          font.label,
                          style: TextStyle(fontFamily: font.family),
                        ),
                        selected: _frame.font == font,
                        onSelected: (_) => _change(_frame.copyWith(font: font)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _PositionPicker(
                  value: _frame.position,
                  onChanged: (v) => _change(_frame.copyWith(position: v)),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.remove_circle_outline),
                    label: const Text('Без надписи'),
                    onPressed: () => setState(() => _addPhrase = false),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The nine anchors read as a little screen, not nine unrelated long labels.
class _PositionPicker extends StatelessWidget {
  const _PositionPicker({required this.value, required this.onChanged});
  final StartupPosition value;
  final ValueChanged<StartupPosition> onChanged;
  static const _directions = [
    Icons.north_west_rounded,
    Icons.north_rounded,
    Icons.north_east_rounded,
    Icons.west_rounded,
    Icons.center_focus_strong_rounded,
    Icons.east_rounded,
    Icons.south_west_rounded,
    Icons.south_rounded,
    Icons.south_east_rounded,
  ];
  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            shape: QDoneShape.of(context, radius: 14, cut: 12),
            color: t.elevatedSurface,
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var row = 0; row < 3; row++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final pos
                          in StartupPosition.values.skip(row * 3).take(3))
                        Semantics(
                          selected: value == pos,
                          child: IconButton(
                            key: ValueKey('startup-anchor-${pos.name}'),
                            tooltip: pos.label,
                            onPressed: () => onChanged(pos),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              shape: QDoneShape.of(context, radius: 10, cut: 7),
                              backgroundColor: value == pos ? t.primary : null,
                              foregroundColor: value == pos
                                  ? (t.primary.computeLuminance() > .179
                                        ? Colors.black
                                        : Colors.white)
                                  : t.foreground,
                            ),
                            icon: Icon(
                              _directions[pos.index],
                              size: value == pos ? 23 : 19,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Место на экране',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(
              value.label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: t.subdued),
            ),
          ],
        ),
      ],
    );
  }
}
