import 'package:qdone/features/startup/domain/startup_composition.dart';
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
  currents('Течения'),
  ribbons('Переплетение');

  const AmbientBackgroundStyle(this.label);
  final String label;
}

enum KeeperMotionStyle {
  qbix('QBiX'),
  specter('Specter'),
  dots('Минимализм');

  const KeeperMotionStyle(this.label);
  final String label;
}

/// Independent widget colour selection. Following QDone remains the migration default.
enum WidgetColorStyle {
  follow('Как в приложении'),
  light('QBiX'),
  dark('Графит'),
  indigo('Индиго'),
  turquoise('Бирюза');

  const WidgetColorStyle(this.label);
  final String label;
}

/// Eligible ordinary launches; Menu and external deep links are never preferences.
enum StartupPage {
  tasks('Задачи'),
  calendar('Календарь'),
  assistant('Чат Кипера');

  const StartupPage(this.label);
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
    this.startupPage = StartupPage.tasks,
    this.interfaceStyle = InterfaceStyle.modern,
    this.ambientBackgroundStyle = AmbientBackgroundStyle.grid,
    this.keeperMotionStyle = KeeperMotionStyle.qbix,
    this.autoStartVoice = false,
    this.themeMode = AppThemeMode.dark,
    this.languageCode = 'ru',
    this.notificationsEnabled = true,
    this.defaultReminderMinutes = 15,
    this.defaultCategoryId = 'personal',
    this.calendarShowCompleted = true,
    this.calendarShowOverdue = true,
    this.calendarShowRecurring = true,
    this.widgetColorStyle = WidgetColorStyle.follow,
    this.widgetTransparency = 0.62,
    this.widgetShowsCompleted = false,
    this.widgetShowsOverdue = true,
    this.widgetTaskLimit = 20,
    this.compactWidget = false,
    this.startupBackgroundPaths = const <String>[],
    this.selectedStartupBackgroundPath,
    this.startupUseCustomBackground = false,
    this.startupCompositions = const {},
  });

  final InterfaceStyle interfaceStyle;
  final AmbientBackgroundStyle ambientBackgroundStyle;
  final KeeperMotionStyle keeperMotionStyle;
  final bool autoStartVoice;
  final DockStyle dockStyle;
  final StartupPage startupPage;
  final AppThemeMode themeMode;
  final String languageCode;
  final bool notificationsEnabled;
  final int defaultReminderMinutes;
  final String defaultCategoryId;
  final bool calendarShowCompleted;
  final bool calendarShowOverdue;
  final bool calendarShowRecurring;
  final WidgetColorStyle widgetColorStyle;
  String get widgetThemeName => widgetColorStyle == WidgetColorStyle.follow
      ? themeMode.name
      : widgetColorStyle.name;
  final double widgetTransparency;
  final bool widgetShowsCompleted;
  final bool widgetShowsOverdue;
  static const maxWidgetTasks = 100;
  final int widgetTaskLimit;
  final bool compactWidget;
  final List<String> startupBackgroundPaths;
  final String? selectedStartupBackgroundPath;
  final bool startupUseCustomBackground;
  final Map<String, StartupComposition> startupCompositions;
  StartupComposition framingFor(String? path) =>
      startupCompositions[path] ?? const StartupComposition();

  UserSettings copyWith({
    AppThemeMode? themeMode,
    DockStyle? dockStyle,
    StartupPage? startupPage,
    InterfaceStyle? interfaceStyle,
    AmbientBackgroundStyle? ambientBackgroundStyle,
    KeeperMotionStyle? keeperMotionStyle,
    bool? autoStartVoice,
    String? languageCode,
    bool? notificationsEnabled,
    int? defaultReminderMinutes,
    String? defaultCategoryId,
    bool? calendarShowCompleted,
    bool? calendarShowOverdue,
    bool? calendarShowRecurring,
    WidgetColorStyle? widgetColorStyle,
    double? widgetTransparency,
    bool? widgetShowsCompleted,
    bool? widgetShowsOverdue,
    int? widgetTaskLimit,
    bool? compactWidget,
    List<String>? startupBackgroundPaths,
    String? selectedStartupBackgroundPath,
    bool clearSelectedStartupBackgroundPath = false,
    bool? startupUseCustomBackground,
    Map<String, StartupComposition>? startupCompositions,
  }) {
    return UserSettings(
      dockStyle: dockStyle ?? this.dockStyle,
      startupPage: startupPage ?? this.startupPage,
      interfaceStyle: interfaceStyle ?? this.interfaceStyle,
      ambientBackgroundStyle:
          ambientBackgroundStyle ?? this.ambientBackgroundStyle,
      keeperMotionStyle: keeperMotionStyle ?? this.keeperMotionStyle,
      autoStartVoice: autoStartVoice ?? this.autoStartVoice,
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
      widgetColorStyle: widgetColorStyle ?? this.widgetColorStyle,
      widgetTransparency: widgetTransparency ?? this.widgetTransparency,
      widgetShowsCompleted: widgetShowsCompleted ?? this.widgetShowsCompleted,
      widgetShowsOverdue: widgetShowsOverdue ?? this.widgetShowsOverdue,
      widgetTaskLimit: widgetTaskLimit ?? this.widgetTaskLimit,
      compactWidget: compactWidget ?? this.compactWidget,
      startupBackgroundPaths:
          startupBackgroundPaths ?? this.startupBackgroundPaths,
      selectedStartupBackgroundPath: clearSelectedStartupBackgroundPath
          ? null
          : selectedStartupBackgroundPath ?? this.selectedStartupBackgroundPath,
      startupCompositions: startupCompositions ?? this.startupCompositions,
      startupUseCustomBackground:
          startupUseCustomBackground ?? this.startupUseCustomBackground,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'dockStyle': dockStyle.name,
    'startupPage': startupPage.name,
    'interfaceStyle': interfaceStyle.name,
    'ambientBackgroundStyle': ambientBackgroundStyle.name,
    'keeperMotionStyle': keeperMotionStyle.name,
    'autoStartVoice': autoStartVoice,
    'themeMode': themeMode.name,
    'languageCode': languageCode,
    'notificationsEnabled': notificationsEnabled,
    'defaultReminderMinutes': defaultReminderMinutes,
    'defaultCategoryId': defaultCategoryId,
    'calendarShowCompleted': calendarShowCompleted,
    'calendarShowOverdue': calendarShowOverdue,
    'calendarShowRecurring': calendarShowRecurring,
    'widgetColorStyle': widgetColorStyle.name,
    'widgetTransparency': widgetTransparency,
    'widgetShowsCompleted': widgetShowsCompleted,
    'widgetShowsOverdue': widgetShowsOverdue,
    'widgetTaskLimit': widgetTaskLimit,
    'compactWidget': compactWidget,
    'startupBackgroundPaths': startupBackgroundPaths,
    'selectedStartupBackgroundPath': selectedStartupBackgroundPath,
    'startupUseCustomBackground': startupUseCustomBackground,
    'startupCompositions': startupCompositions.map(
      (k, v) => MapEntry(k, v.toJson()),
    ),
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
      keeperMotionStyle: _enumByName(
        KeeperMotionStyle.values,
        json['keeperMotionStyle'],
        KeeperMotionStyle.qbix,
      ),
      autoStartVoice: json['autoStartVoice'] == true,
      startupPage: _enumByName(
        StartupPage.values,
        json['startupPage'],
        StartupPage.tasks,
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
      widgetColorStyle: _enumByName(
        WidgetColorStyle.values,
        json['widgetColorStyle'],
        WidgetColorStyle.follow,
      ),
      widgetTransparency:
          (json['widgetTransparency'] as num?)?.toDouble() ?? 0.62,
      widgetShowsCompleted: json['widgetShowsCompleted'] as bool? ?? false,
      widgetShowsOverdue: json['widgetShowsOverdue'] as bool? ?? true,
      widgetTaskLimit: (json['widgetTaskLimit'] as int? ?? 5).clamp(
        1,
        maxWidgetTasks,
      ),
      compactWidget: json['compactWidget'] as bool? ?? false,
      startupBackgroundPaths: _stringList(json['startupBackgroundPaths']),
      startupCompositions: {
        if (json['startupCompositions'] case final Map frames)
          for (final path in _stringList(json['startupBackgroundPaths']))
            if (frames[path] is Map)
              path: StartupComposition.fromJson(frames[path]),
      },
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
