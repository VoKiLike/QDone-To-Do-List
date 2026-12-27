/// Non-destructive framing and optional caption, local to one imported photo.
/// All coordinates describe fractions of the available crop, not screen pixels.
enum StartupFont {
  onest('Onest', 'QDoneText'),
  unbounded('Unbounded', 'QDoneUnbounded'),
  caveat('Caveat', 'QDoneHand');

  const StartupFont(this.label, this.family);
  final String label;
  final String family;
}

enum StartupPosition {
  topLeft('Сверху слева', -1, -1),
  topCenter('Сверху по центру', 0, -1),
  topRight('Сверху справа', 1, -1),
  centerLeft('В центре слева', -1, 0),
  center('По центру', 0, 0),
  centerRight('В центре справа', 1, 0),
  bottomLeft('Снизу слева', -1, 1),
  bottomCenter('Снизу по центру', 0, 1),
  bottomRight('Снизу справа', 1, 1);

  const StartupPosition(this.label, this.x, this.y);
  final String label;
  final double x;
  final double y;
}

class StartupComposition {
  const StartupComposition({
    this.x = .5,
    this.y = .5,
    this.zoom = 1,
    this.phrase = '',
    this.position = StartupPosition.topCenter,
    this.font = StartupFont.onest,
  });
  final double x, y, zoom;
  final String phrase;
  final StartupPosition position;
  final StartupFont font;
  static const int maxLetters = 96;
  static const double maxZoom = 3;

  StartupComposition copyWith({
    double? x,
    double? y,
    double? zoom,
    String? phrase,
    StartupPosition? position,
    StartupFont? font,
  }) => StartupComposition(
    x: _number(x ?? this.x, .5, 0, 1),
    y: _number(y ?? this.y, .5, 0, 1),
    zoom: _number(zoom ?? this.zoom, 1, 1, maxZoom),
    phrase: _caption(phrase ?? this.phrase),
    position: position ?? this.position,
    font: font ?? this.font,
  );

  Map<String, Object> toJson() => {
    'x': x,
    'y': y,
    'zoom': zoom,
    'phrase': phrase,
    'position': position.name,
    'font': font.name,
  };

  static StartupComposition fromJson(Object? json) {
    if (json is! Map) return const StartupComposition();
    return StartupComposition(
      x: _number(json['x'], .5, 0, 1),
      y: _number(json['y'], .5, 0, 1),
      zoom: _number(json['zoom'], 1, 1, maxZoom),
      phrase: _caption(json['phrase']),
      position:
          StartupPosition.values
              .where((e) => e.name == json['position'])
              .firstOrNull ??
          StartupPosition.topCenter,
      font:
          StartupFont.values.where((e) => e.name == json['font']).firstOrNull ??
          StartupFont.onest,
    );
  }

  static String _caption(Object? value) =>
      value is String ? String.fromCharCodes(value.runes.take(maxLetters)) : '';
  static double _number(Object? v, double fallback, double min, double max) =>
      v is num && v.isFinite ? v.clamp(min, max).toDouble() : fallback;
}
