import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:qdone/features/onboarding/presentation/tour_invitation.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/core/widgets/palette_ripple.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/constants/app_constants.dart';
import 'package:qdone/core/localization/qdone_localizations.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/modal_glass_surface.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';
import 'package:qdone/core/widgets/qdone_modal_presenter.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';
import 'package:qdone/features/home_widget/presentation/widget_settings.dart';
import 'package:qdone/features/settings/data/backup_file_service.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';
import 'package:qdone/features/startup/presentation/startup_editor.dart';
import 'package:qdone/features/startup/domain/startup_composition.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

class MenuPage extends ConsumerWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.isClassicQDone) return const _ClassicMenu();
    final strings = QDoneLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: QDoneRouteHeading(strings.text('menu'), large: true),
        body: (context, top) => ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            top + 8,
            18,
            MediaQuery.paddingOf(context).bottom + 16,
          ),
          children: [
            KeyedSubtree(
              key: TourTarget.settingsLink.key,
              child: _MenuLink(
                Icons.tune_rounded,
                'Кастомизация',
                'Интерфейс, фон, иконка и навигация',
                () => context.push('/menu/customization'),
              ),
            ),
            _MenuLink(
              Icons.chat_bubble_outline_rounded,
              'Локальный помощник',
              'Диалоги и черновики задач на устройстве',
              () => context.go('/assistant'),
            ),
            _MenuLink(
              Icons.explore_outlined,
              'Экскурсия по QDone',
              'Задачи, уведомления и оформление',
              () => openQDoneTour(context, ref),
            ),
            for (final section in _MenuArea.values)
              _MenuLink(section.icon, section.title, section.subtitle, () {
                if (section == _MenuArea.widget) {
                  context.push('/menu/widget');
                  return;
                }
                _pushMenuSection(context, _AreaPage(section));
              }),
          ],
        ),
      ),
    );
  }
}

// Classic keeps 0.5.12's scrolling stack of round, translucent setting
// panels. Unlike the original, every expensive section is lazy; platform
// diagnostics and completion history aren't subscribed to on menu entry.
class _ClassicMenu extends ConsumerWidget {
  const _ClassicMenu();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    final bottom = MediaQuery.paddingOf(context).bottom;
    final panels = <WidgetBuilder>[
      (c) => _SettingsSection(
        children: [
          _ThemeSelector(settings: settings),
          const Divider(height: 24),
          QDoneSettingsEntry(
            key: TourTarget.settingsLink.key,
            padding: EdgeInsets.zero,
            leading: const Icon(Icons.tune_rounded),
            title: 'Кастомизация',
            subtitle: 'Интерфейс, фон, иконка и навигация',
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => c.push('/menu/customization'),
          ),
        ],
      ),
      (c) => GlassPanel(
        onTap: () => c.go('/assistant'),
        child: const _SectionTitle(
          icon: Icons.chat_bubble_outline_rounded,
          title: 'Локальный помощник',
        ),
      ),
      (c) => GlassPanel(
        child: QDoneSettingsEntry(
          leading: const Icon(Icons.explore_outlined),
          title: 'Экскурсия по QDone',
          subtitle: 'Пройти ещё раз',
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openQDoneTour(c, ref),
        ),
      ),
      (c) => _StartupScreenSettings(settings: settings),
      (c) => _NotificationSettings(settings: settings),
      (c) => _CalendarSettings(settings: settings),
      (c) => WidgetSettings(settings: settings),
      (c) => GlassPanel(
        onTap: () => _pushMenuSection(c, const _KnowledgeBasePage()),
        child: const _SectionTitle(
          icon: Icons.auto_stories_outlined,
          title: 'Библиотека знаний',
        ),
      ),
      (c) => Consumer(
        builder: (_, sectionRef, _) => _HistorySettings(
          completed:
              sectionRef.watch(completedTasksPageProvider).valueOrNull ??
              const <Task>[],
          completedCount: sectionRef.watch(
            tasksControllerProvider.select(
              (v) => v.valueOrNull?.counts.completed ?? 0,
            ),
          ),
        ),
      ),
      (c) => const _DataManagementSettings(),
      (c) => const _AboutPanel(),
      (c) => const _LanguageInfo(),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: QDoneRouteHeading(
          QDoneLocalizations.of(context).text('menu'),
          large: true,
        ),
        body: (context, top) => ListView.separated(
          key: const PageStorageKey('menu-classic'),
          cacheExtent: 0,
          padding: EdgeInsets.fromLTRB(18, top + 8, 18, bottom + 16),
          itemCount: panels.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (c, i) => panels[i](c),
        ),
      ),
    );
  }
}

class _AppearanceSelector extends ConsumerWidget {
  const _AppearanceSelector({required this.settings});
  final UserSettings settings;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controls = ref.read(settingsControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle(
          icon: Icons.dashboard_customize_outlined,
          title: 'Интерфейс',
        ),
        const SizedBox(height: 6),
        Text(
          'Меняется только оформление. Задачи и напоминания остаются на месте.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.subdued(context)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final style in InterfaceStyle.values)
              ChoiceChip(
                color: qDoneChoiceInk(context),
                label: Text(style.label),
                selected: style == settings.interfaceStyle,
                onSelected: (on) {
                  if (on) controls.setInterfaceStyle(style);
                },
              ),
          ],
        ),
        const Divider(height: 32),
        const _SectionTitle(
          icon: Icons.waves_rounded,
          title: 'Анимированный фон',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final style in AmbientBackgroundStyle.values)
              ChoiceChip(
                color: qDoneChoiceInk(context),
                label: Text(style.label),
                selected: style == settings.ambientBackgroundStyle,
                onSelected: (on) {
                  if (on) controls.setAmbientBackgroundStyle(style);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _MenuLink extends StatelessWidget {
  const _MenuLink(this.icon, this.title, this.subtitle, this.open);
  final IconData icon;
  final String title, subtitle;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      QDoneSettingsEntry(
        leading: QDoneShape.isAngular(context)
            ? Icon(icon)
            : DecoratedBox(
                decoration: ShapeDecoration(
                  color: AppColors.primaryFor(context).withValues(alpha: .10),
                  shape: const QDoneShape(radius: 12, cut: 15),
                ),
                child: SizedBox.square(
                  dimension: 40,
                  child: Icon(
                    icon,
                    size: 21,
                    color: AppColors.primaryFor(context),
                  ),
                ),
              ),
        title: title,
        subtitle: subtitle,
        trailing: const Icon(Icons.arrow_forward_rounded, size: 19),
        onTap: open,
      ),
      Divider(height: 1, color: AppColors.line(context).withValues(alpha: .52)),
    ],
  );
}

enum _MenuArea {
  alarms(
    'Напоминания',
    'Разрешения и время по умолчанию',
    Icons.notifications_outlined,
  ),
  calendar(
    'Календарь',
    'Какие задачи показывать',
    Icons.calendar_today_outlined,
  ),
  widget(
    'Виджет Android',
    'Вид и состав на рабочем столе',
    Icons.widgets_outlined,
  ),
  knowledge(
    'Библиотека знаний',
    'Как устроен QDone',
    Icons.auto_stories_outlined,
  ),
  history(
    'История выполненных',
    'Посмотреть и восстановить задачи',
    Icons.history_rounded,
  ),
  data('Данные', 'Резервная копия и перенос', Icons.save_outlined),
  about('О приложении', 'Версия и язык', Icons.info_outline);

  const _MenuArea(this.title, this.subtitle, this.icon);
  final String title, subtitle;
  final IconData icon;
}

// Keep the original full-screen subpages in dock mode. With sidebar routing,
// keep its navigation gesture/scope and page-level back button available.
void _pushMenuSection(BuildContext context, Widget page) {
  final fullscreen = !QDoneSidebarButton.isVisible(context);
  Navigator.of(context, rootNavigator: fullscreen).push(
    MaterialPageRoute<void>(
      builder: (_) => fullscreen
          ? LiquidBackground(
              child: SafeArea(top: false, bottom: false, child: page),
            )
          : page,
    ),
  );
}

class ReminderPreferencesPage extends StatelessWidget {
  const ReminderPreferencesPage({super.key});
  @override
  Widget build(BuildContext context) => const _AreaPage(_MenuArea.alarms);
}

class AndroidWidgetPreferencesPage extends StatelessWidget {
  const AndroidWidgetPreferencesPage({super.key});
  @override
  Widget build(BuildContext context) => const _AreaPage(_MenuArea.widget);
}

class _AreaPage extends ConsumerWidget {
  const _AreaPage(this.area);
  final _MenuArea area;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    if (area == _MenuArea.knowledge) return const _KnowledgeBasePage();
    final body = switch (area) {
      _MenuArea.alarms => _NotificationSettings(
        settings: settings,
        guide: true,
      ),
      _MenuArea.calendar => _CalendarSettings(settings: settings),
      _MenuArea.widget => WidgetSettings(settings: settings, guide: true),
      _MenuArea.history => _HistorySettings(
        completed:
            ref.watch(completedTasksPageProvider).valueOrNull ?? const <Task>[],
        completedCount: ref.watch(
          tasksControllerProvider.select(
            (x) => x.valueOrNull?.counts.completed ?? 0,
          ),
        ),
      ),
      _MenuArea.data => const _DataManagementSettings(),
      _MenuArea.about => const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_AboutPanel(), SizedBox(height: 16), _LanguageInfo()],
      ),
      _MenuArea.knowledge => const SizedBox.shrink(),
    };
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: QDoneRouteHeading(area.title, back: true),
        body: (context, top) => ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            top + 8,
            18,
            MediaQuery.paddingOf(context).bottom + 18,
          ),
          children: [body],
        ),
      ),
    );
  }
}

class CustomizationPage extends ConsumerWidget {
  const CustomizationPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: const QDoneRouteHeading('Кастомизация', back: true),
        body: (context, top) => ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            top + 8,
            18,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            _ThemeSelector(settings: settings, guide: true),
            const Divider(height: 36),
            const _SectionTitle(
              icon: Icons.view_week_outlined,
              title: 'Навигация',
            ),
            const SizedBox(height: 6),
            Wrap(
              key: TourTarget.navStyle.key,
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in DockStyle.values)
                  ChoiceChip(
                    color: qDoneChoiceInk(context),
                    label: Text(s.label),
                    selected: s == settings.dockStyle,
                    onSelected: (_) => ref
                        .read(settingsControllerProvider.notifier)
                        .update(settings.copyWith(dockStyle: s)),
                  ),
              ],
            ),
            const Divider(height: 36),
            const _SectionTitle(
              icon: Icons.launch_rounded,
              title: 'Стартовая страница',
            ),
            const SizedBox(height: 4),
            const Text('Что открыть при запуске с иконки приложения.'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final page in StartupPage.values)
                  ChoiceChip(
                    key: ValueKey('startup-page-${page.name}'),
                    color: qDoneChoiceInk(context),
                    label: Text(page.label),
                    selected: page == settings.startupPage,
                    onSelected: (selected) {
                      if (selected) {
                        ref
                            .read(settingsControllerProvider.notifier)
                            .update(settings.copyWith(startupPage: page));
                      }
                    },
                  ),
              ],
            ),
            const Divider(height: 36),
            _AppearanceSelector(settings: settings),
            const Divider(height: 36),
            const _LauncherOptions(),
            const Divider(height: 36),
            _StartupScreenSettings(settings: settings),
          ],
        ),
      ),
    );
  }
}

class _LauncherOptions extends ConsumerStatefulWidget {
  const _LauncherOptions();
  @override
  ConsumerState<_LauncherOptions> createState() => _LauncherOptionsState();
}

class _LauncherOptionsState extends ConsumerState<_LauncherOptions> {
  static const channel = MethodChannel('qdone/launcher_icon');
  static const choices = {
    'original': 'Оригинал',
    'inverse': 'Инверсия',
    'winter': 'Зимняя',
    'accent': 'Акцент',
    'cube_black': 'Чёрный куб',
    'cube_white': 'Белый куб',
  };
  String? active;
  bool waiting = true, available = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await channel.invokeMethod<String>('get');
      if (mounted) {
        setState(() {
          active = result;
          waiting = false;
          available = choices.containsKey(result);
        });
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          waiting = false;
          available = false;
        });
      }
    } on PlatformException {
      if (mounted) {
        setState(() {
          waiting = false;
          available = false;
        });
      }
    }
  }

  Future<void> _pick(String id) async {
    if (waiting || !available || active == id) return;
    setState(() => waiting = true);
    try {
      final actual = await channel.invokeMethod<String>('set', id);
      if (mounted) {
        setState(() => active = actual);
        // Reinstall future alarms with the new status glyph, never clear them.
        ref.read(tasksControllerProvider.notifier).scheduleNotificationRefresh();
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сменить иконку. Текущая иконка сохранена.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _SectionTitle(
        icon: Icons.apps_outlined,
        title: 'Иконка приложения',
      ),
      if (!available)
        const Text('Смена иконки доступна в Android-приложении.')
      else
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final e in choices.entries)
              ChoiceChip(
                color: qDoneChoiceInk(context),
                label: Text(e.value),
                avatar: Image.asset(
                  'assets/images/launcher/${e.key}.png',
                  width: 23,
                  height: 23,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.apps_rounded, size: 19),
                ),
                selected: e.key == active,
                onSelected: waiting ? null : (_) => _pick(e.key),
              ),
          ],
        ),
    ],
  );
}

class _ThemeSelector extends ConsumerWidget {
  const _ThemeSelector({required this.settings, this.guide = false});
  final bool guide;

  final UserSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const paletteModes = <AppThemeMode>[
      AppThemeMode.dark,
      AppThemeMode.light,
      AppThemeMode.indigo,
      AppThemeMode.turquoise,
    ];
    final controller = ref.read(settingsControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _SectionTitle(icon: Icons.contrast_rounded, title: 'Тема'),
        const SizedBox(height: 4),
        Text(
          'Выберите палитру интерфейса',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.subdued(context)),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          key: guide ? TourTarget.palette.key : null,
          builder: (context, constraints) {
            final scaledLabel = MediaQuery.textScalerOf(context).scale(14);
            final twoColumns = constraints.maxWidth < 336 || scaledLabel > 18;
            final columns = twoColumns ? 2 : 4;
            final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 12,
              children: [
                for (final mode in paletteModes)
                  SizedBox(
                    width: width,
                    child: Builder(
                      builder: (tileContext) => _ThemePaletteCard(
                        mode: mode,
                        tokens: _tokensForThemeMode(
                          mode,
                          settings.interfaceStyle,
                        ),
                        selected: settings.themeMode == mode,
                        onTap: () {
                          if (settings.themeMode != mode) {
                            PaletteRipple.select(
                              tileContext,
                              _tokensForThemeMode(
                                mode,
                                settings.interfaceStyle,
                              ).canvas,
                              () => controller.setThemeMode(mode),
                            );
                          }
                        },
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        _SystemThemeCard(
          selected: settings.themeMode == AppThemeMode.system,
          onTap: () => PaletteRipple.select(
            context,
            AppColors.surface(context),
            () => controller.setThemeMode(AppThemeMode.system),
          ),
        ),
      ],
    );
  }
}

class _ThemePaletteCard extends StatelessWidget {
  const _ThemePaletteCard({
    required this.mode,
    required this.tokens,
    required this.selected,
    required this.onTap,
  });

  final AppThemeMode mode;
  final QDoneThemeTokens tokens;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Тема ${mode.label}',
      child: QDoneTapFeedback(
        onTap: onTap,
        borderRadius: radius,
        builder: (context, tapped) {
          final border = selected
              ? tokens.primary
              : tapped
              ? AppColors.primaryFor(context)
              : AppColors.line(context);
          return AnimatedScale(
            scale: tapped ? 0.97 : 1,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: Column(
              children: <Widget>[
                AnimatedContainer(
                  height: 76,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  decoration: QDoneShape.surface(
                    context,
                    BoxDecoration(
                      gradient: tokens.backgroundGradient,
                      borderRadius: radius,
                      border: Border.all(
                        color: border,
                        width: selected ? 2 : 1.1,
                      ),
                      boxShadow: selected
                          ? <BoxShadow>[
                              BoxShadow(
                                color: tokens.primary.withValues(alpha: 0.24),
                                blurRadius: 14,
                                offset: const Offset(0, 7),
                              ),
                            ]
                          : const <BoxShadow>[],
                    ),
                    radius: 18,
                    cut: 22,
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        left: 9,
                        right: 9,
                        top: 11,
                        child: Container(
                          height: 9,
                          decoration: BoxDecoration(
                            color: tokens.elevatedSurface,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 9,
                        right: 22,
                        top: 28,
                        child: Container(
                          height: 22,
                          decoration: QDoneShape.surface(
                            context,
                            BoxDecoration(
                              color: tokens.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: tokens.line.withValues(alpha: 0.82),
                              ),
                            ),
                            radius: 8,
                            cut: 12,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 7,
                        bottom: 7,
                        child: AnimatedContainer(
                          width: 20,
                          height: 20,
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: selected
                                ? tokens.primary
                                : tokens.elevatedSurface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected ? tokens.primary : tokens.line,
                            ),
                          ),
                          child: Icon(
                            Icons.check_rounded,
                            size: 13,
                            color: selected
                                ? tokens.accentForeground
                                : tokens.subdued,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  mode.label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: selected
                        ? AppColors.foreground(context)
                        : AppColors.subdued(context),
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SystemThemeCard extends StatelessWidget {
  const _SystemThemeCard({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    final accent = AppColors.primaryFor(context);
    return QDoneTapFeedback(
      onTap: onTap,
      borderRadius: radius,
      builder: (context, tapped) {
        final border = selected || tapped ? accent : AppColors.line(context);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(10),
          decoration: QDoneShape.surface(
            context,
            BoxDecoration(
              color: AppColors.elevatedSurface(context),
              borderRadius: radius,
              border: Border.all(color: border, width: selected ? 1.8 : 1.1),
            ),
            radius: 18,
            cut: 22,
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: QDoneShape.surface(
                  context,
                  BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Color(0xFFF4F3EF),
                        Color(0xFFF4F3EF),
                        Color(0xFF10182B),
                        Color(0xFF10182B),
                      ],
                      stops: <double>[0, 0.49, 0.51, 1],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.line(context)),
                  ),
                  radius: 14,
                  cut: 18,
                ),
                child: Icon(
                  Icons.brightness_auto_rounded,
                  color: selected ? accent : AppColors.foreground(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      AppThemeMode.system.label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Следует настройке устройства',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.subdued(context),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                width: 24,
                height: 24,
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  color: selected ? accent : AppColors.mutedSurface(context),
                  shape: BoxShape.circle,
                  border: Border.all(color: border),
                ),
                child: Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: selected
                      ? AppColors.accentForegroundFor(context)
                      : AppColors.subdued(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

QDoneThemeTokens _tokensForThemeMode(AppThemeMode mode, InterfaceStyle style) {
  return switch (mode) {
    AppThemeMode.light =>
      style == InterfaceStyle.classic
          ? QDoneThemeTokens.classicLight
          : QDoneThemeTokens.light,
    AppThemeMode.indigo => QDoneThemeTokens.indigo,
    AppThemeMode.turquoise => QDoneThemeTokens.turquoise,
    AppThemeMode.dark || AppThemeMode.system => QDoneThemeTokens.graphite,
  };
}

class _LanguageInfo extends StatelessWidget {
  const _LanguageInfo();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SectionTitle(icon: Icons.language_rounded, title: 'Язык'),
        SizedBox(height: 10),
        _ReadonlyChip(icon: Icons.translate_rounded, label: 'Русский'),
      ],
    );
  }
}

class _StartupScreenSettings extends ConsumerWidget {
  const _StartupScreenSettings({required this.settings});

  final UserSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedPath = settings.selectedStartupBackgroundPath;
    final hasCustom =
        settings.startupUseCustomBackground && selectedPath != null;
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.wallpaper_outlined,
          title: 'Экран запуска',
        ),
        const SizedBox(height: 8),
        Text(
          'Обычно сразу открываются задачи. Если выбрать фото, оно появится при запуске на 4 секунды. Его можно пропустить.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.subdued(context)),
        ),
        const SizedBox(height: 12),
        ClipPath(
          clipper: ShapeBorderClipper(
            shape: QDoneShape.adapt(
              context,
              monochrome: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              radius: 19,
              cut: 24,
            ),
          ),
          child: Center(
            child: SizedBox(
              height: 154,
              width: (154 * MediaQuery.sizeOf(context).aspectRatio)
                  .clamp(72.0, 320.0)
                  .toDouble(),
              child: Semantics(
                image: true,
                label: hasCustom
                    ? 'Предпросмотр выбранного фото'
                    : 'Предпросмотр знака QBiX',
                child: StartupArtwork(
                  photo: startupPhoto(context, hasCustom ? selectedPath : null),
                  composition: settings.framingFor(selectedPath),
                  markWidth: 48,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            NeonActionButton(
              onPressed: () => _pickBackground(context, ref),
              icon: const Icon(Icons.add_photo_alternate_rounded),
              label: const Text('Выбрать фон'),
            ),
            if (hasCustom)
              NeonActionButton(
                icon: const Icon(Icons.crop_free_rounded),
                label: const Text('Кадр и надпись'),
                onPressed: () async {
                  final controller = ref.read(
                    settingsControllerProvider.notifier,
                  );
                  final edit = await editStartupPhoto(
                    context,
                    selectedPath,
                    settings.framingFor(selectedPath),
                  );
                  if (edit != null) {
                    await controller.applyStartupComposition(
                      selectedPath,
                      edit,
                    );
                  }
                },
              ),
            NeonActionButton(
              onPressed: hasCustom
                  ? () => ref
                        .read(settingsControllerProvider.notifier)
                        .resetStartupBackground()
                  : null,
              icon: const Icon(Icons.wallpaper_rounded),
              style: NeonControlStyle.quiet,
              label: const Text('Стандартный фон'),
            ),
            NeonActionButton(
              onPressed: hasCustom
                  ? () => _removeBackground(context, ref, selectedPath)
                  : null,
              icon: const Icon(Icons.delete_outline_rounded),
              style: NeonControlStyle.danger,
              label: const Text('Удалить фон'),
            ),
          ],
        ),
        if (settings.startupBackgroundPaths.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: settings.startupBackgroundPaths
                .take(6)
                .map(
                  (path) => _QDoneOptionChip(
                    selected: path == selectedPath && hasCustom,
                    icon: Icons.image_rounded,
                    label: Text(
                      'Фон ${settings.startupBackgroundPaths.indexOf(path) + 1}',
                    ),
                    onSelected: (_) => ref
                        .read(settingsControllerProvider.notifier)
                        .selectStartupBackground(path),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }

  Future<void> _pickBackground(BuildContext context, WidgetRef ref) async {
    try {
      final added = await ref
          .read(settingsControllerProvider.notifier)
          .addStartupBackground(
            edit: (path) async => context.mounted
                ? editStartupPhoto(context, path, const StartupComposition())
                : null,
          );
      if (added && context.mounted) {
        _showSnack(context, 'Фон экрана запуска обновлён');
      }
    } catch (_) {
      if (context.mounted) {
        _showSnack(context, 'Не удалось выбрать изображение');
      }
    }
  }

  Future<void> _removeBackground(
    BuildContext context,
    WidgetRef ref,
    String path,
  ) async {
    await ref
        .read(settingsControllerProvider.notifier)
        .removeStartupBackground(path);
    if (context.mounted) {
      _showSnack(context, 'Фон удалён');
    }
  }
}

// A permission dialog can resolve without a pause/resume on vendor devices.
final _notificationChecksRevision = StateProvider.autoDispose<int>((ref) => 0);

class _NotificationSettings extends ConsumerWidget {
  const _NotificationSettings({required this.settings, this.guide = false});
  final bool guide;

  final UserSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.notifications_active_rounded,
          title: 'Уведомления',
        ),
        const SizedBox(height: 8),
        _SwitchRow(
          icon: Icons.notifications_rounded,
          title: 'Локальные уведомления',
          subtitle: settings.notificationsEnabled
              ? 'Добавлять напоминание при создании задачи. Доступ Android указан ниже.'
              : 'Не добавлять напоминание по умолчанию',
          value: settings.notificationsEnabled,
          onChanged: (value) => _setNotifications(context, ref, value),
        ),
        const SizedBox(height: 8),
        Text(
          'Напоминание по умолчанию',
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <int>[0, 15, 30, 60].map((minutes) {
            return _QDoneOptionChip(
              selected: settings.defaultReminderMinutes == minutes,
              label: Text(minutes == 0 ? 'В срок' : 'За $minutes мин'),
              onSelected: (_) => ref
                  .read(settingsControllerProvider.notifier)
                  .setDefaultReminderMinutes(minutes),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        NeonActionButton(
          key: guide ? TourTarget.permission.key : null,
          onPressed: () => _requestPermission(context, ref),
          icon: const Icon(Icons.verified_user_rounded),
          label: const Text('Запросить разрешение'),
        ),
        const SizedBox(height: 10),
        _NotificationDiagnostics(
          key: ValueKey(ref.watch(_notificationChecksRevision)),
          enabled: settings.notificationsEnabled,
        ),
      ],
    );
  }

  Future<void> _setNotifications(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    if (value) {
      // App preference and Android delivery permission are separate. A denied
      // OS prompt must not erase the user's explicit choice in QDone.
      await ref
          .read(settingsControllerProvider.notifier)
          .setNotificationsEnabled(true);
      if (!context.mounted) return;
      await _requestPermission(context, ref);
      return;
    }
    // A refresh already queued by the task list must see the disabled
    // preference after the explicit clear, not reinstall the same alarms.
    await ref
        .read(settingsControllerProvider.notifier)
        .setNotificationsEnabled(false);
    await ref.read(tasksControllerProvider.notifier).cancelAllNotifications();
    await ref
        .read(notificationBackgroundWorkerProvider)
        .configure(enabled: false);
  }

  Future<void> _requestPermission(BuildContext context, WidgetRef ref) async {
    final gate = ref.read(reminderPermissionGateProvider);
    final service = ref.read(notificationServiceProvider);
    final result = await gate.check(explicit: true);
    if (!context.mounted) return;
    if (result.status == ReminderAccessStatus.ready) {
      await ref
          .read(settingsControllerProvider.notifier)
          .setNotificationsEnabled(true);
      if (!context.mounted) return;
    }
    final enabled =
        ref
            .read(settingsControllerProvider)
            .valueOrNull
            ?.notificationsEnabled ??
        false;
    var refreshFailed = false;
    final worker = ref.read(notificationBackgroundWorkerProvider);
    final scheduler = ref.read(notificationSchedulerProvider);
    try {
      await worker.configure(enabled: enabled);
    } catch (_) {
      refreshFailed = true;
    }
    try {
      final status = await scheduler.reconcile();
      refreshFailed |= status.failedCount != 0;
    } catch (_) {
      refreshFailed = true;
    }
    if (!context.mounted) return;
    ref.read(_notificationChecksRevision.notifier).state++;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            refreshFailed && result.status == ReminderAccessStatus.ready
                ? '${result.message} Не удалось обновить всё расписание. Нажмите «Восстановить расписание».'
                : result.message,
          ),
          action: result.canOpenSettings
              ? SnackBarAction(
                  label: 'Настройки',
                  onPressed: () async {
                    if (!await service.openAndroidNotificationSettings() &&
                        messenger.mounted) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Android → Настройки → Приложения → QDone → Уведомления.',
                          ),
                        ),
                      );
                    }
                  },
                )
              : null,
        ),
      );
  }
}

class _NotificationDiagnostics extends ConsumerStatefulWidget {
  const _NotificationDiagnostics({super.key, required this.enabled});
  final bool enabled;

  @override
  ConsumerState<_NotificationDiagnostics> createState() =>
      _NotificationDiagnosticsState();
}

class _NotificationDiagnosticsState
    extends ConsumerState<_NotificationDiagnostics>
    with WidgetsBindingObserver {
  late Future<_NotificationDiagnosticsData> _diagnostics;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _diagnostics = _load(ref);
  }

  @override
  void didUpdateWidget(_NotificationDiagnostics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _diagnostics = _load(ref);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reload() => setState(() {
    _diagnostics = _load(ref);
  });
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_NotificationDiagnosticsData>(
      future: _diagnostics,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final capability = data?.capability;
        final scheduler = data?.scheduler;
        return DecoratedBox(
          decoration: QDoneShape.surface(
            context,
            BoxDecoration(
              color: AppColors.primaryFor(context).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppColors.primaryFor(context).withValues(alpha: 0.28),
              ),
            ),
            radius: 18,
            cut: 22,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _DiagnosticLine(
                  icon: Icons.notifications_rounded,
                  label: 'Системные уведомления',
                  value: _permissionLabel(capability?.postPermissionEnabled),
                ),
                if (capability?.channelEnabled == false)
                  const _DiagnosticLine(
                    icon: Icons.notifications_off_outlined,
                    label: 'Канал «Задачи QDONE»',
                    value: 'выключен в Android',
                  ),
                const SizedBox(height: 6),
                _DiagnosticLine(
                  icon: Icons.alarm_on_rounded,
                  label: 'Точные будильники Android',
                  value: _permissionLabel(capability?.exactAlarmsEnabled),
                ),
                const SizedBox(height: 6),
                _DiagnosticLine(
                  icon: Icons.schedule_rounded,
                  label: 'Запланировано',
                  value: scheduler == null
                      ? 'проверяем'
                      : '${scheduler.scheduledCount}/'
                            '${scheduler.maxScheduledCount}',
                ),
                if (scheduler != null && scheduler.failedCount > 0) ...[
                  const SizedBox(height: 6),
                  _DiagnosticLine(
                    icon: Icons.warning_amber_rounded,
                    label: 'Не удалось запланировать',
                    value: '${scheduler.failedCount}',
                  ),
                ],
                const SizedBox(height: 6),
                _DiagnosticLine(
                  icon: Icons.sync_rounded,
                  label: 'Последняя полная синхронизация',
                  value: _formatSyncTime(scheduler?.lastSyncedAt),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    NeonActionButton(
                      onPressed: () => _repair(context, ref),
                      icon: const Icon(Icons.settings_backup_restore_rounded),
                      label: const Text('Восстановить расписание'),
                    ),
                    if (capability?.notificationsEnabled == false)
                      NeonActionButton(
                        onPressed: () async {
                          final opened = await ref
                              .read(notificationServiceProvider)
                              .openAndroidNotificationSettings();
                          if (!opened && context.mounted) {
                            _showSnack(
                              context,
                              'Android → Настройки → QDone → Уведомления.',
                            );
                          }
                        },
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('Настройки Android'),
                      ),
                    if (capability?.exactAlarmsEnabled == false)
                      NeonActionButton(
                        onPressed: () => _requestExact(context, ref),
                        icon: const Icon(Icons.alarm_add_rounded),
                        style: NeonControlStyle.quiet,
                        label: const Text('Разрешить точные'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<_NotificationDiagnosticsData> _load(WidgetRef ref) async {
    return _NotificationDiagnosticsData(
      capability: await ref
          .read(notificationServiceProvider)
          .capabilityStatus(),
      scheduler: await ref.read(notificationSchedulerProvider).status(),
    );
  }

  Future<void> _repair(BuildContext context, WidgetRef ref) async {
    final enabled =
        ref
            .read(settingsControllerProvider)
            .valueOrNull
            ?.notificationsEnabled ??
        true;
    try {
      final status = await ref
          .read(notificationSchedulerProvider)
          .reconcile(forceReset: true);
      if (mounted) {
        _reload();
      }
      if (context.mounted) {
        _showSnack(context, _scheduleOutcome(status, enabled: enabled));
      }
    } catch (_) {
      if (context.mounted) {
        _showSnack(
          context,
          'Не удалось обновить расписание. Попробуйте ещё раз.',
        );
      }
    }
  }

  Future<void> _requestExact(BuildContext context, WidgetRef ref) async {
    final allowed = await ref
        .read(notificationServiceProvider)
        .requestExactAlarmPermission();
    if (allowed) {
      await ref.read(notificationSchedulerProvider).reconcile();
    }
    if (mounted) {
      _reload();
    }
    if (context.mounted) {
      _showSnack(
        context,
        allowed
            ? 'Точные уведомления разрешены'
            : 'Будет использован неточный безопасный режим',
      );
    }
  }

  String _permissionLabel(bool? value) {
    if (value == null) {
      return 'проверяем';
    }
    return value ? 'доступно' : 'требует разрешения';
  }

  String _formatSyncTime(DateTime? value) {
    if (value == null) {
      return 'ещё не запускалась';
    }
    final local = value.toLocal();
    return '${local.day.toString().padLeft(2, '0')}.'
        '${local.month.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

String _scheduleOutcome(
  NotificationSchedulerStatus status, {
  required bool enabled,
}) {
  if (!enabled) return 'Напоминания выключены в QDone.';
  if (status.permissionDenied) {
    return 'Уведомления заблокированы в настройках устройства.';
  }
  if (status.failedCount > 0) {
    return 'Запланировано: ${status.scheduledCount}. '
        'Не удалось запланировать: ${status.failedCount}.';
  }
  return 'Расписание обновлено. Ближайших напоминаний: ${status.scheduledCount}.';
}

class _NotificationDiagnosticsData {
  const _NotificationDiagnosticsData({
    required this.capability,
    required this.scheduler,
  });

  final NotificationCapabilityStatus capability;
  final NotificationSchedulerStatus scheduler;
}

class _DiagnosticLine extends StatelessWidget {
  const _DiagnosticLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final caption = Text(label, style: Theme.of(context).textTheme.labelLarge);
    final reading = Text(
      value,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: AppColors.subdued(context),
        fontWeight: FontWeight.w800,
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final stacked =
            bounds.maxWidth < 270 ||
            MediaQuery.textScalerOf(context).scale(14) > 20;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.primaryFor(context)),
            const SizedBox(width: 8),
            if (stacked)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [caption, reading],
                ),
              )
            else ...[
              Expanded(child: caption),
              const SizedBox(width: 6),
              Flexible(child: reading),
            ],
          ],
        );
      },
    );
  }
}

class _CalendarSettings extends ConsumerWidget {
  const _CalendarSettings({required this.settings});

  final UserSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(settingsControllerProvider.notifier);
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.calendar_month_rounded,
          title: 'Календарь',
        ),
        const SizedBox(height: 10),
        _SwitchRow(
          icon: Icons.done_all_rounded,
          title: 'Точки выполненных задач',
          subtitle: 'Показывать выполненные задачи на календаре',
          value: settings.calendarShowCompleted,
          onChanged: controller.setCalendarShowCompleted,
        ),
        _SwitchRow(
          icon: Icons.warning_rounded,
          title: 'Точки просроченных задач',
          subtitle: 'Выделять просроченные задачи на календаре',
          value: settings.calendarShowOverdue,
          onChanged: controller.setCalendarShowOverdue,
        ),
        _SwitchRow(
          icon: Icons.repeat_rounded,
          title: 'Точки повторяющихся задач',
          subtitle: 'Показывать повторы и ежедневные задачи',
          value: settings.calendarShowRecurring,
          onChanged: controller.setCalendarShowRecurring,
        ),
      ],
    );
  }
}

class _HistorySettings extends ConsumerWidget {
  const _HistorySettings({
    required this.completed,
    required this.completedCount,
  });

  final List<Task> completed;
  final int completedCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.inventory_2_rounded,
          title: 'История выполненных',
        ),
        const SizedBox(height: 8),
        Text(
          completedCount == 0
              ? 'Архив выполненных задач пуст'
              : 'В архиве задач: $completedCount '
                    '(показаны последние ${completed.length})',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            NeonActionButton(
              onPressed: () => _showHistory(context, ref, completed),
              icon: const Icon(Icons.list_alt_rounded),
              label: const Text('Открыть историю'),
            ),
            NeonActionButton(
              onPressed: completedCount == 0
                  ? null
                  : () => _clearCompleted(context, ref),
              icon: const Icon(Icons.cleaning_services_rounded),
              style: NeonControlStyle.danger,
              label: const Text('Очистить'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _clearCompleted(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirm(
      context,
      title: 'Очистить историю?',
      message: 'Выполненные и архивные задачи будут удалены безвозвратно.',
    );
    if (!confirmed) {
      return;
    }
    await ref.read(tasksControllerProvider.notifier).clearCompleted();
    if (context.mounted) {
      _showSnack(context, 'История очищена');
    }
  }

  void _showHistory(BuildContext context, WidgetRef ref, List<Task> tasks) {
    QDoneModalPresenter.showSheet<void>(
      context: context,
      builder: (context) => _CompletedTasksSheet(tasks: tasks),
    );
  }
}

class _KnowledgeBasePage extends StatelessWidget {
  const _KnowledgeBasePage();

  static const _groups = <_KnowledgeGroup>[
    _KnowledgeGroup(
      title: 'Навигация',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.calendar_month_rounded,
          'Календарь',
          'Открывает планирование по дням, точки задач и список задач выбранной даты.',
        ),
        _KnowledgeItem(
          Icons.check_circle_rounded,
          'Задачи',
          'Главный обзор: просроченные, текущие, будущие и выполненные задачи.',
        ),
        _KnowledgeItem(
          Icons.tune_rounded,
          'Меню',
          'Настройки, история, виджет, экспорт данных и справочная информация.',
        ),
      ],
    ),
    _KnowledgeGroup(
      title: 'Состояния задач',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.warning_rounded,
          'Просрочено',
          'День задачи закончился, а она не выполнена. Задача на сегодня остаётся текущей до полуночи, даже если напоминание уже сработало.',
        ),
        _KnowledgeItem(
          Icons.done_rounded,
          'Выполнить',
          'Отмечает задачу как завершенную или переносит повторяющуюся задачу на следующий срок.',
        ),
        _KnowledgeItem(
          Icons.done_all_rounded,
          'Выполнено',
          'Задача находится в истории выполненных и не пропадает из приложения.',
        ),
        _KnowledgeItem(
          Icons.inventory_2_rounded,
          'Архив',
          'Раздел для выполненных и архивных задач с восстановлением и очисткой.',
        ),
      ],
    ),
    _KnowledgeGroup(
      title: 'Действия',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.add_rounded,
          'Добавить',
          'Создает задачу на выбранную дату или открывает форму новой задачи.',
        ),
        _KnowledgeItem(
          Icons.edit_rounded,
          'Изменить',
          'Открывает форму редактирования названия, даты, повтора и напоминаний.',
        ),
        _KnowledgeItem(
          Icons.snooze_rounded,
          'Отложить',
          'Переносит задачу на ближайшее удобное время, например на 15 минут или 1 час.',
        ),
        _KnowledgeItem(
          Icons.delete_outline_rounded,
          'Удалить',
          'Удаляет задачу из локального хранилища.',
        ),
        _KnowledgeItem(
          Icons.restore_rounded,
          'Восстановить',
          'Возвращает выполненную задачу обратно в активный список.',
        ),
      ],
    ),
    _KnowledgeGroup(
      title: 'Планирование',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.notifications_rounded,
          'Напоминание',
          'Локальное уведомление для задачи. В форме задачи можно выбрать, за сколько минут, часов или дней уведомлять.',
        ),
        _KnowledgeItem(
          Icons.repeat_rounded,
          'Повтор',
          'Ежедневные, еженедельные, месячные и пользовательские повторы, включая интервалы вроде раз в 2 недели или раз в 2 месяца.',
        ),
        _KnowledgeItem(
          Icons.bolt_rounded,
          'Текущие',
          'Все незавершённые задачи на сегодня, в том числе те, у которых уже наступило время напоминания.',
        ),
        _KnowledgeItem(
          Icons.next_plan_rounded,
          'Будущие',
          'Задачи, запланированные после сегодняшнего дня.',
        ),
      ],
    ),
    _KnowledgeGroup(
      title: 'Настройки и данные',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.contrast_rounded,
          'Тема',
          'Переключает темную, светлую или системную тему приложения.',
        ),
        _KnowledgeItem(
          Icons.widgets_rounded,
          'Android-виджет',
          'Позволяет добавить виджет, выбрать план или фокус и настроить видимость выполненных задач.',
        ),
        _KnowledgeItem(
          Icons.import_export_rounded,
          'Экспорт и импорт',
          'Сохраняет задачи и настройки в JSON-файл или буфер обмена, а также восстанавливает данные из выбранного файла или вставленного JSON.',
        ),
        _KnowledgeItem(
          Icons.verified_user_rounded,
          'Разрешение',
          'Запрашивает системный доступ к локальным уведомлениям.',
        ),
      ],
    ),
    _KnowledgeGroup(
      title: 'Android и Huawei',
      items: <_KnowledgeItem>[
        _KnowledgeItem(
          Icons.battery_saver_rounded,
          'Huawei Pura 70',
          'Если напоминания приходят нестабильно, проверьте автозапуск QDONE и работу в фоне в настройках батареи Huawei. Это системное ограничение Android/HarmonyOS, а не отдельная настройка внутри приложения.',
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: QDoneRouteMasthead(
        header: const QDoneRouteHeading('Библиотека знаний', back: true),
        body: (context, top) => ListView(
          padding: EdgeInsets.fromLTRB(18, top + 8, 18, bottomPadding),
          children: <Widget>[
            const Text(
              'Значки сгруппированы по смыслу. Цвет и контекст могут меняться, но действие остается тем же.',
            ),
            const SizedBox(height: 16),
            ..._groups.map((group) => _KnowledgeGroupView(group: group)),
          ],
        ),
      ),
    );
  }
}

class _KnowledgeGroupView extends StatelessWidget {
  const _KnowledgeGroupView({required this.group});

  final _KnowledgeGroup group;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            group.title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          ...group.items.map((item) => _KnowledgeTile(item: item)),
        ],
      ),
    );
  }
}

class _KnowledgeTile extends StatelessWidget {
  const _KnowledgeTile({required this.item});

  final _KnowledgeItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: QDoneShape.surface(
          context,
          BoxDecoration(
            color: AppColors.secondaryFor(context).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppColors.secondaryFor(context).withValues(alpha: 0.24),
            ),
          ),
          radius: 18,
          cut: 22,
        ),
        child: ListTile(
          leading: Icon(item.icon, color: AppColors.secondaryFor(context)),
          title: Text(
            item.title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: QDoneBrandRichText(item.description),
        ),
      ),
    );
  }
}

class _KnowledgeGroup {
  const _KnowledgeGroup({required this.title, required this.items});

  final String title;
  final List<_KnowledgeItem> items;
}

class _KnowledgeItem {
  const _KnowledgeItem(this.icon, this.title, this.description);

  final IconData icon;
  final String title;
  final String description;
}

class _DataManagementSettings extends ConsumerWidget {
  const _DataManagementSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.import_export_rounded,
          title: 'Управление данными',
        ),
        const SizedBox(height: 8),
        const QDoneBrandRichText(
          'Импорт: резервные копии QDone 0.5.12, Preview и старые списки задач. '
          'Экспорт: формат v4.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            NeonActionButton(
              onPressed: () => _exportData(context, ref),
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Экспорт'),
            ),
            NeonActionButton(
              onPressed: () => _importData(context, ref),
              icon: const Icon(Icons.download_rounded),
              style: NeonControlStyle.quiet,
              label: const Text('Импорт'),
            ),
          ],
        ),
      ],
    );
  }

  Future<String> _buildBackup(WidgetRef ref) async {
    final repository = ref.read(taskRepositoryProvider);
    final backup = await repository.completionTransaction(
      () async => (
        tasks: await repository.readAll(),
        history: await repository.readCompletionHistory(),
      ),
    );
    final settings =
        ref.read(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    return QDoneBackup.encode(
      tasks: backup.tasks,
      settings: settings,
      completions: backup.history,
    );
  }

  Future<void> _exportData(BuildContext context, WidgetRef ref) async {
    final backup = await _buildBackup(ref);
    if (!context.mounted) {
      return;
    }
    final action = await QDoneModalPresenter.showAppDialog<_ExportAction>(
      context: context,
      builder: (context) => _ExportDialog(backup: backup),
    );
    if (action == null || !context.mounted) {
      return;
    }
    switch (action) {
      case _ExportAction.copy:
        await Clipboard.setData(ClipboardData(text: backup));
        if (context.mounted) {
          _showSnack(context, 'JSON экспортирован в буфер обмена');
        }
        break;
      case _ExportAction.file:
        await _saveBackupFile(context, ref, backup);
        break;
    }
  }

  Future<void> _saveBackupFile(
    BuildContext context,
    WidgetRef ref,
    String backup,
  ) async {
    try {
      final savedFile = await ref
          .read(backupFileServiceProvider)
          .exportBackupJson(backup);
      if (!context.mounted) {
        return;
      }
      _showSnack(context, 'Файл экспорта сохранён: $savedFile');
    } catch (error) {
      if (context.mounted) {
        _showSnack(context, 'Не удалось сохранить файл: $error');
      }
    }
  }

  Future<void> _importData(BuildContext context, WidgetRef ref) async {
    final result = await QDoneModalPresenter.showAppDialog<_ImportResult>(
      context: context,
      builder: (context) =>
          _ImportDialog(fileService: ref.read(backupFileServiceProvider)),
    );
    if (result == null || !context.mounted) {
      return;
    }
    await _applyImport(context, ref, result.payload, source: result.source);
  }

  Future<void> _applyImport(
    BuildContext context,
    WidgetRef ref,
    QDoneBackupPayload payload, {
    required String source,
  }) async {
    final confirmed = await _confirm(
      context,
      title: 'Импортировать данные?',
      message:
          'Задач в файле: ${payload.tasks.length}. Список в этом приложении будет заменён, не объединён. '
          'Сначала сохраним локальную копию текущих данных. '
          'Старая версия 0.5.12 не включает журнал выполнений и файлы заставок в обычный JSON.',
    );
    if (!confirmed) {
      return;
    }
    final repository = ref.read(taskRepositoryProvider);
    final settingsController = ref.read(settingsControllerProvider.notifier);
    final before = await repository.completionTransaction(
      () async => (
        tasks: await repository.readAll(),
        history: await repository.readCompletionHistory(),
      ),
    );
    final previousSettings =
        ref.read(settingsControllerProvider).valueOrNull ??
        const UserSettings();
    final importedSettings = payload.settingsFor(previousSettings);
    final importedTasks = payload.tasks;
    try {
      await ref
          .read(backupFileServiceProvider)
          .saveBackupJson(
            QDoneBackup.encode(
              tasks: before.tasks,
              settings: previousSettings,
              completions: before.history,
            ),
            fileName:
                'qdone-before-import-${DateTime.now().microsecondsSinceEpoch}.json',
          );
    } catch (error) {
      if (context.mounted) {
        _showSnack(context, 'Не удалось сохранить копию. Данные не изменены.');
      }
      return;
    }

    try {
      await ref.read(tasksControllerProvider.notifier).cancelAllNotifications();
      await repository.completionTransaction(() async {
        await repository.restoreBackup(importedTasks, payload.completions);
        final actual = await repository.readAll();
        final history = await repository.readCompletionHistory();
        final byId = {for (final t in actual) t.id: jsonEncode(t.toJson())};
        final marks = {for (final c in history) c.key: c};
        if (actual.length != importedTasks.length ||
            importedTasks.any((t) => byId[t.id] != jsonEncode(t.toJson())) ||
            history.length != payload.completions.length ||
            payload.completions.any((c) {
              final m = marks[c.key];
              return m == null ||
                  m.id != c.id ||
                  m.completedDay != c.completedDay ||
                  m.completedAt.millisecondsSinceEpoch ~/ 1000 !=
                      c.completedAt.millisecondsSinceEpoch ~/ 1000;
            })) {
          throw StateError('Проверка содержимого резервной копии не пройдена.');
        }
      });
      await settingsController.update(importedSettings);
      await ref
          .read(notificationBackgroundWorkerProvider)
          .configure(enabled: importedSettings.notificationsEnabled);
      final schedule = await ref
          .read(notificationSchedulerProvider)
          .reconcile(forceReset: true);
      await ref.read(tasksControllerProvider.notifier).load();
      await _syncWidgetAfterImport(ref, importedSettings);
      if (context.mounted) {
        _showSnack(
          context,
          'Импортировано задач: ${importedTasks.length}. '
          '${_scheduleOutcome(schedule, enabled: importedSettings.notificationsEnabled)}',
        );
      }
    } catch (error) {
      await repository.restoreBackup(before.tasks, before.history);
      await settingsController.update(previousSettings);
      await ref
          .read(notificationBackgroundWorkerProvider)
          .configure(enabled: previousSettings.notificationsEnabled);
      await ref.read(notificationSchedulerProvider).reconcile(forceReset: true);
      await ref.read(tasksControllerProvider.notifier).load();
      if (context.mounted) {
        _showSnack(context, 'Импорт отменён, исходные данные восстановлены.');
      }
    }
  }

  Future<void> _syncWidgetAfterImport(
    WidgetRef ref,
    UserSettings settings,
  ) async {
    try {
      final service = ref.read(homeWidgetSyncServiceProvider);
      await service.publishSnapshot(
        await service.buildRollingSnapshot(
          taskRepository: ref.read(taskRepositoryProvider),
          settings: settings,
          asOf: DateTime.now(),
        ),
      );
    } catch (_) {
      // Import is valid even on platforms without an Android home widget.
    }
  }
}

class _AboutPanel extends StatelessWidget {
  const _AboutPanel();

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      children: <Widget>[
        const _SectionTitle(
          icon: Icons.info_outline_rounded,
          title: 'О приложении',
        ),
        const SizedBox(height: 8),
        const QDoneBrandRichText(
          'QDONE - умный планировщик с календарем, повторяющимися задачами, напоминаниями, локальной историей и поддержкой Android-виджета.',
        ),
        const SizedBox(height: 14),
        Text(
          'Версия ${AppConstants.appVersion}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 4),
        Semantics(
          label: 'Разработчик: ${AppConstants.studioName}',
          excludeSemantics: true,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Разработчик:',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Image.asset(
                'assets/images/qbix_wordmark.png',
                height: MediaQuery.textScalerOf(context).scale(18),
                color: AppColors.foreground(context),
                colorBlendMode: BlendMode.srcIn,
                filterQuality: FilterQuality.medium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CompletedTasksSheet extends ConsumerWidget {
  const _CompletedTasksSheet({required this.tasks});

  final List<Task> tasks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ModalGlassSurface(
      padding: EdgeInsets.fromLTRB(
        16,
        18,
        16,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'История выполненных',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          if (tasks.isEmpty)
            const Text('Выполненных задач пока нет')
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: tasks.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final task = tasks[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(task.title),
                    subtitle: Text(
                      task.completedAt == null
                          ? task.status.label
                          : 'Выполнено ${task.completedAt!.day.toString().padLeft(2, '0')}.${task.completedAt!.month.toString().padLeft(2, '0')}',
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: <Widget>[
                        QDoneMaterialTapFeedback(
                          onTap: () async {
                            await ref
                                .read(tasksControllerProvider.notifier)
                                .restore(task);
                            if (context.mounted) {
                              QDoneModalPresenter.close(context);
                            }
                          },
                          semanticLabel: 'Восстановить',
                          borderRadius: BorderRadius.circular(24),
                          child: IconButton(
                            tooltip: 'Восстановить',
                            onPressed: () {},
                            icon: const Icon(Icons.restore_rounded),
                          ),
                        ),
                        QDoneMaterialTapFeedback(
                          onTap: () async {
                            await ref
                                .read(tasksControllerProvider.notifier)
                                .delete(task);
                            if (context.mounted) {
                              QDoneModalPresenter.close(context);
                            }
                          },
                          semanticLabel: 'Удалить',
                          borderRadius: BorderRadius.circular(24),
                          child: IconButton(
                            tooltip: 'Удалить',
                            onPressed: () {},
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

enum _ExportAction { copy, file }

class _ImportResult {
  const _ImportResult({required this.payload, required this.source});

  final QDoneBackupPayload payload;
  final String source;
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.backup});

  final String backup;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.backup);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Экспорт JSON'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _controller,
          readOnly: true,
          minLines: 6,
          maxLines: 10,
          decoration: const InputDecoration(
            label: QDoneBrandRichText('JSON QDONE'),
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: <Widget>[
        QDoneMaterialTapFeedback(
          onTap: () => QDoneModalPresenter.close(context),
          semanticLabel: 'Отмена',
          child: TextButton(onPressed: () {}, child: const Text('Отмена')),
        ),
        QDoneMaterialTapFeedback(
          onTap: () => QDoneModalPresenter.close(context, _ExportAction.file),
          semanticLabel: 'Сохранить файл',
          child: TextButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.save_alt_rounded),
            label: const Text('Сохранить файл'),
          ),
        ),
        QDoneMaterialTapFeedback(
          onTap: () => QDoneModalPresenter.close(context, _ExportAction.copy),
          semanticLabel: 'Копировать',
          child: FilledButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Копировать'),
          ),
        ),
      ],
    );
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.fileService});

  final BackupFileService fileService;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final _controller = TextEditingController();
  String? _error;
  bool _isPickingFile = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Импорт JSON'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _controller,
          minLines: 6,
          maxLines: 10,
          decoration: InputDecoration(
            label: const QDoneBrandRichText('Вставьте JSON QDONE'),
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: <Widget>[
        QDoneMaterialTapFeedback(
          onTap: () => QDoneModalPresenter.close(context),
          semanticLabel: 'Отмена',
          child: TextButton(onPressed: () {}, child: const Text('Отмена')),
        ),
        QDoneMaterialTapFeedback(
          onTap: _isPickingFile ? null : _pickFile,
          semanticLabel: _isPickingFile ? 'Открываем файл' : 'Выбрать файл',
          child: TextButton.icon(
            onPressed: _isPickingFile ? null : () {},
            icon: const Icon(Icons.file_open_rounded),
            label: Text(_isPickingFile ? 'Открываем...' : 'Выбрать файл'),
          ),
        ),
        QDoneMaterialTapFeedback(
          onTap: _isPickingFile ? null : _pickLatestLocalExport,
          semanticLabel: 'Последний экспорт',
          child: TextButton.icon(
            onPressed: _isPickingFile ? null : () {},
            icon: const Icon(Icons.history_rounded),
            label: const Text('Последний экспорт'),
          ),
        ),
        QDoneMaterialTapFeedback(
          onTap: () {
            try {
              QDoneModalPresenter.close(
                context,
                _ImportResult(
                  payload: QDoneBackup.decode(_controller.text),
                  source: 'вставленного JSON',
                ),
              );
            } on FormatException catch (error) {
              setState(() => _error = error.message);
            } catch (_) {
              setState(() => _error = 'Не удалось прочитать файл');
            }
          },
          semanticLabel: 'Импортировать',
          child: FilledButton(
            onPressed: () {},
            child: const Text('Импортировать'),
          ),
        ),
      ],
    );
  }

  Future<void> _pickFile() async {
    if (!widget.fileService.supportsSystemFileDialogs) {
      setState(() => _error = 'Файловый импорт доступен на Android');
      return;
    }
    setState(() {
      _isPickingFile = true;
      _error = null;
    });
    try {
      final raw = await widget.fileService.pickBackupJson();
      if (!mounted) {
        return;
      }
      if (raw == null || raw.trim().isEmpty) {
        setState(() => _error = 'Выбор файла отменён');
        return;
      }
      QDoneModalPresenter.close(
        context,
        _ImportResult(
          payload: QDoneBackup.decode(raw),
          source: 'выбранного файла',
        ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Системный выбор файла недоступен: $error. '
              'Можно вставить JSON вручную или выбрать последний экспорт.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingFile = false);
      }
    }
  }

  Future<void> _pickLatestLocalExport() async {
    setState(() {
      _isPickingFile = true;
      _error = null;
    });
    try {
      final raw = await widget.fileService.readLatestLocalBackupJson();
      if (!mounted) {
        return;
      }
      if (raw == null || raw.trim().isEmpty) {
        setState(() => _error = 'Локальных файлов экспорта пока нет');
        return;
      }
      QDoneModalPresenter.close(
        context,
        _ImportResult(
          payload: QDoneBackup.decode(raw),
          source: 'последнего локального экспорта',
        ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Не удалось прочитать последний экспорт: $error',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingFile = false);
      }
    }
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: 28,
      opacity: 0.24,
      borderOpacity: 0.18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, color: AppColors.primaryFor(context)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return NeonSwitchTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      value: value,
      onChanged: onChanged,
    );
  }
}

class _ReadonlyChip extends StatelessWidget {
  const _ReadonlyChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return _QDoneOptionChip(selected: false, icon: icon, label: Text(label));
  }
}

class _QDoneOptionChip extends StatelessWidget {
  const _QDoneOptionChip({
    required this.selected,
    required this.label,
    this.icon,
    this.onSelected,
  });

  final bool selected;
  final Widget label;
  final IconData? icon;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    final enabled = onSelected != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final primary = AppColors.primaryFor(context);
    final secondary = AppColors.secondaryFor(context);
    final radius = BorderRadius.circular(16);
    final baseFill = selected ? secondary : AppColors.elevatedSurface(context);
    final baseBorder = selected
        ? secondary.withValues(alpha: isLight ? 0.72 : 0.42)
        : AppColors.line(context).withValues(alpha: isLight ? 1 : 0.50);
    final foreground = selected
        ? Theme.of(context).colorScheme.onSecondary
        : enabled
        ? AppColors.foreground(context)
        : AppColors.subdued(context).withValues(alpha: isLight ? 0.78 : 0.60);
    final labelStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: foreground,
      fontWeight: FontWeight.w900,
      letterSpacing: 0,
    );

    return QDoneTapFeedback(
      onTap: enabled ? () => onSelected?.call(!selected) : null,
      borderRadius: radius,
      builder: (context, tapped) {
        final fill = tapped
            ? Color.alphaBlend(
                primary.withValues(alpha: isLight ? 0.20 : 0.26),
                baseFill,
              )
            : baseFill;
        final border = tapped ? primary : baseBorder;
        return AnimatedScale(
          scale: tapped && enabled && !still ? 0.98 : 1,
          duration: still ? Duration.zero : const Duration(milliseconds: 130),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            constraints: BoxConstraints(minHeight: enabled ? 48 : 42),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: QDoneShape.surface(
              context,
              BoxDecoration(
                color: fill,
                borderRadius: radius,
                border: Border.all(color: border, width: 1.05),
                boxShadow: selected || tapped
                    ? <BoxShadow>[
                        BoxShadow(
                          color: (tapped ? primary : secondary).withValues(
                            alpha: tapped
                                ? isLight
                                      ? 0.20
                                      : 0.28
                                : isLight
                                ? 0.18
                                : 0.22,
                          ),
                          blurRadius: tapped ? 22 : 18,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : const <BoxShadow>[],
              ),
              radius: 18,
              cut: 22,
            ),
            child: DefaultTextStyle.merge(
              style: labelStyle,
              child: IconTheme.merge(
                data: IconThemeData(color: foreground, size: 18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (selected) ...<Widget>[
                      const Icon(Icons.check_rounded, size: 18),
                      const SizedBox(width: 7),
                    ] else if (icon != null) ...<Widget>[
                      Icon(icon, size: 18),
                      const SizedBox(width: 7),
                    ],
                    Flexible(child: label),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  return await QDoneModalPresenter.showAppDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: <Widget>[
            QDoneMaterialTapFeedback(
              onTap: () => QDoneModalPresenter.close(context, false),
              semanticLabel: 'Отмена',
              child: TextButton(onPressed: () {}, child: const Text('Отмена')),
            ),
            QDoneMaterialTapFeedback(
              onTap: () => QDoneModalPresenter.close(context, true),
              semanticLabel: 'Продолжить',
              child: FilledButton(
                onPressed: () {},
                child: const Text('Продолжить'),
              ),
            ),
          ],
        ),
      ) ??
      false;
}

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
