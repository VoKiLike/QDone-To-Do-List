import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

/// Visual presentation only: both modes read and write the very same tasks.
enum InterfaceStyle {
  modern('Новый'),
  classic('Классический');

  const InterfaceStyle(this.label);
  final String label;
}

enum AmbientBackgroundStyle {
  grid('Сетка'),
  aurora('Сияние'),
  currents('Течения');

  const AmbientBackgroundStyle(this.label);
  final String label;
}

enum DockStyle {
  liquid('Волна'),
  rail('Линия'),
  tabs('Клавиши'),
  frost('Стекло'),
  sidebar('Боковая панель');

  const DockStyle(this.label);
  final String label;
}

class UserSettings {
  const UserSettings({
    this.dockStyle = DockStyle.liquid,
    this.interfaceStyle = InterfaceStyle.modern,
    this.ambientBackgroundStyle = AmbientBackgroundStyle.grid,
    this.themeMode = AppThemeMode.dark,
    this.languageCode = 'ru',
    this.notificationsEnabled = true,
    this.defaultReminderMinutes = 15,
    this.defaultCategoryId = 'personal',
    this.calendarShowCompleted = true,
    this.calendarShowOverdue = true,
    this.calendarShowRecurring = true,
    this.widgetTransparency = 0.62,
    this.widgetShowsCompleted = false,
    this.widgetTaskLimit = 5,
    this.compactWidget = false,
    this.startupBackgroundPaths = const <String>[],
    this.selectedStartupBackgroundPath,
    this.startupUseCustomBackground = false,
  });

  final InterfaceStyle interfaceStyle;
  final AmbientBackgroundStyle ambientBackgroundStyle;
  final DockStyle dockStyle;
  final AppThemeMode themeMode;
  final String languageCode;
  final bool notificationsEnabled;
  final int defaultReminderMinutes;
  final String defaultCategoryId;
  final bool calendarShowCompleted;
  final bool calendarShowOverdue;
  final bool calendarShowRecurring;
  final double widgetTransparency;
  final bool widgetShowsCompleted;
  final int widgetTaskLimit;
  final bool compactWidget;
  final List<String> startupBackgroundPaths;
  final String? selectedStartupBackgroundPath;
  final bool startupUseCustomBackground;

  UserSettings copyWith({
    AppThemeMode? themeMode,
    DockStyle? dockStyle,
    InterfaceStyle? interfaceStyle,
    AmbientBackgroundStyle? ambientBackgroundStyle,
    String? languageCode,
    bool? notificationsEnabled,
    int? defaultReminderMinutes,
    String? defaultCategoryId,
    bool? calendarShowCompleted,
    bool? calendarShowOverdue,
    bool? calendarShowRecurring,
    double? widgetTransparency,
    bool? widgetShowsCompleted,
    int? widgetTaskLimit,
    bool? compactWidget,
    List<String>? startupBackgroundPaths,
    String? selectedStartupBackgroundPath,
    bool clearSelectedStartupBackgroundPath = false,
    bool? startupUseCustomBackground,
  }) {
    return UserSettings(
      dockStyle: dockStyle ?? this.dockStyle,
      interfaceStyle: interfaceStyle ?? this.interfaceStyle,
      ambientBackgroundStyle:
          ambientBackgroundStyle ?? this.ambientBackgroundStyle,
      themeMode: themeMode ?? this.themeMode,
      languageCode: languageCode ?? this.languageCode,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      defaultReminderMinutes:
          defaultReminderMinutes ?? this.defaultReminderMinutes,
      defaultCategoryId: defaultCategoryId ?? this.defaultCategoryId,
      calendarShowCompleted:
          calendarShowCompleted ?? this.calendarShowCompleted,
      calendarShowOverdue: calendarShowOverdue ?? this.calendarShowOverdue,
      calendarShowRecurring:
          calendarShowRecurring ?? this.calendarShowRecurring,
      widgetTransparency: widgetTransparency ?? this.widgetTransparency,
      widgetShowsCompleted: widgetShowsCompleted ?? this.widgetShowsCompleted,
      widgetTaskLimit: widgetTaskLimit ?? this.widgetTaskLimit,
      compactWidget: compactWidget ?? this.compactWidget,
      startupBackgroundPaths:
          startupBackgroundPaths ?? this.startupBackgroundPaths,
      selectedStartupBackgroundPath: clearSelectedStartupBackgroundPath
          ? null
          : selectedStartupBackgroundPath ?? this.selectedStartupBackgroundPath,
      startupUseCustomBackground:
          startupUseCustomBackground ?? this.startupUseCustomBackground,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'dockStyle': dockStyle.name,
    'interfaceStyle': interfaceStyle.name,
    'ambientBackgroundStyle': ambientBackgroundStyle.name,
    'themeMode': themeMode.name,
    'languageCode': languageCode,
    'notificationsEnabled': notificationsEnabled,
    'defaultReminderMinutes': defaultReminderMinutes,
    'defaultCategoryId': defaultCategoryId,
    'calendarShowCompleted': calendarShowCompleted,
    'calendarShowOverdue': calendarShowOverdue,
    'calendarShowRecurring': calendarShowRecurring,
    'widgetTransparency': widgetTransparency,
    'widgetShowsCompleted': widgetShowsCompleted,
    'widgetTaskLimit': widgetTaskLimit,
    'compactWidget': compactWidget,
    'startupBackgroundPaths': startupBackgroundPaths,
    'selectedStartupBackgroundPath': selectedStartupBackgroundPath,
    'startupUseCustomBackground': startupUseCustomBackground,
  };

  factory UserSettings.fromJson(Map<String, dynamic> json) {
    return UserSettings(
      interfaceStyle: _enumByName(
        InterfaceStyle.values,
        json['interfaceStyle'],
        InterfaceStyle.modern,
      ),
      ambientBackgroundStyle: _enumByName(
        AmbientBackgroundStyle.values,
        json['ambientBackgroundStyle'],
        AmbientBackgroundStyle.grid,
      ),
      dockStyle: _enumByName(
        DockStyle.values,
        json['dockStyle'],
        DockStyle.liquid,
      ),
      themeMode: _enumByName(
        AppThemeMode.values,
        json['themeMode'],
        AppThemeMode.dark,
      ),
      languageCode: 'ru',
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      defaultReminderMinutes: json['defaultReminderMinutes'] as int? ?? 15,
      defaultCategoryId: json['defaultCategoryId'] as String? ?? 'personal',
      calendarShowCompleted: json['calendarShowCompleted'] as bool? ?? true,
      calendarShowOverdue: json['calendarShowOverdue'] as bool? ?? true,
      calendarShowRecurring: json['calendarShowRecurring'] as bool? ?? true,
      widgetTransparency:
          (json['widgetTransparency'] as num?)?.toDouble() ?? 0.62,
      widgetShowsCompleted: json['widgetShowsCompleted'] as bool? ?? false,
      widgetTaskLimit: json['widgetTaskLimit'] as int? ?? 5,
      compactWidget: json['compactWidget'] as bool? ?? false,
      startupBackgroundPaths: _stringList(json['startupBackgroundPaths']),
      selectedStartupBackgroundPath:
          json['selectedStartupBackgroundPath'] as String?,
      startupUseCustomBackground:
          json['startupUseCustomBackground'] as bool? ?? false,
    );
  }
}

List<String> _stringList(Object? value) {
  if (value is! List) {
    return const <String>[];
  }
  return value.whereType<String>().where((path) => path.isNotEmpty).toList();
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) {
    return fallback;
  }
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return fallback;
}
