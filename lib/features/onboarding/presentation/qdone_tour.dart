import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_modal.dart';

/// Each practice action opens the actual QDone surface. Pop takes the user
/// back to the same step. No sample tasks, preference snapshots or model calls.
class QDoneTour extends ConsumerStatefulWidget {
  const QDoneTour({
    super.key,
    required this.customization,
    required this.widgetSettings,
    required this.reminderSettings,
  });
  final WidgetBuilder customization, widgetSettings, reminderSettings;

  @override
  ConsumerState<QDoneTour> createState() => _QDoneTourState();
}

enum _Stop {
  task(
    Icons.add_task_rounded,
    'Первая задача',
    'Задачи  ›  + Задача',
    'Дайте задаче короткое название. Если есть срок, выберите день и время. Большое дело можно разбить на подзадачи.',
    'Откроется обычная форма. Можно осмотреться и закрыть её: без нажатия «Создать задачу» задача не появится.',
    'Открыть форму',
  ),
  alarms(
    Icons.notifications_active_outlined,
    'Напоминание вовремя',
    'Меню  ›  Напоминания',
    'В форме задачи выберите, за сколько предупредить. Android отдельно решает, может ли QDone показывать уведомления.',
    'Разрешение можно дать сейчас или позже. Отказ не мешает создавать задачи.',
    'Включить уведомления',
  ),
  appearance(
    Icons.tune_rounded,
    'Свой QDone',
    'Меню  ›  Кастомизация',
    'Начните с палитры. Ниже выберите стиль интерфейса и навигацию: нижнюю панель или боковое меню. Фон, иконку и заставку можно менять отдельно.',
    'Попробуйте другую палитру. Она применяется сразу, и при возврате даже эта экскурсия будет в новой теме. Задачи остаются на месте.',
    'Выбрать оформление',
  ),
  widget(
    Icons.widgets_outlined,
    'План на рабочем столе',
    'Меню  ›  Виджет Android',
    '«План дня» показывает список задач, «Фокус» оставляет одну. Настройте прозрачность и решите, нужны ли просроченные или выполненные задачи.',
    'Откройте настройки виджета. Если рабочий стол поддерживает добавление из приложения, там же можно закрепить виджет.',
    'Настроить виджет',
  );

  const _Stop(
    this.icon,
    this.title,
    this.path,
    this.intro,
    this.practice,
    this.action,
  );
  final IconData icon;
  final String title, path, intro, practice, action;
}

class _QDoneTourState extends ConsumerState<QDoneTour>
    with WidgetsBindingObserver {
  int _index = 0, _statusGeneration = 0;
  bool _busy = false, _requested = false;
  ReminderAccessResult? _access;
  String? _note;
  final _scroll = ScrollController();
  _Stop get _stop => _Stop.values[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stop == _Stop.alarms && !_busy) {
      unawaited(_inspect());
    }
  }

  Future<void> _inspect() async {
    final generation = ++_statusGeneration;
    try {
      final result = await ref.read(reminderPermissionGateProvider).inspect();
      if (mounted && _stop == _Stop.alarms && generation == _statusGeneration) {
        setState(() => _access = result);
      }
    } catch (_) {
      // No automatic prompt. Stale/unknown status isn't a green checkmark.
      if (mounted && generation == _statusGeneration) {
        setState(() => _access = null);
      }
    }
  }

  void _move(int step) {
    if (_busy || step < 0 || step >= _Stop.values.length) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      ++_statusGeneration;
      _index = step;
      _note = null;
    });
    if (_stop == _Stop.alarms) unawaited(_inspect());
  }

  Future<void> _page(WidgetBuilder builder) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (c) =>
          ColoredBox(color: AppColors.surface(c), child: builder(c)),
    ),
  );

  Future<void> _practice() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
      ++_statusGeneration;
    });
    try {
      switch (_stop) {
        case _Stop.task:
          bool saved = false;
          await TaskFormModal.show(context, ref, onSaved: () => saved = true);
          if (mounted) {
            setState(
              () => _note = saved
                  ? 'Задача сохранена. Найдёте её в списке задач.'
                  : 'Форма закрыта. Новая задача не добавлена.',
            );
          }
        case _Stop.alarms:
          if (!_appNotificationsOn) {
            await _page(widget.reminderSettings);
            if (mounted) await _inspect();
          } else if (_access?.status == ReminderAccessStatus.ready) {
            await _page(widget.reminderSettings);
            if (mounted) await _inspect();
          } else if (_requested && _access?.canOpenSettings == true) {
            final opened = await ref
                .read(notificationServiceProvider)
                .openAndroidNotificationSettings();
            if (mounted) {
              if (opened) {
                await _inspect();
              } else {
                setState(
                  () => _note =
                      'Настройки Android → Приложения → QDone → Уведомления.',
                );
              }
            }
          } else {
            final result = await ref
                .read(reminderPermissionGateProvider)
                .check(explicit: true);
            if (!mounted) return;
            setState(() {
              _access = result;
              _requested = true;
            });
            if (result.status == ReminderAccessStatus.ready) {
              ref
                  .read(tasksControllerProvider.notifier)
                  .scheduleNotificationRefresh();
            }
          }
        case _Stop.appearance:
          await _page(widget.customization);
        case _Stop.widget:
          await _page(widget.widgetSettings);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _note = 'Не удалось открыть. Можно повторить или перейти дальше.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _appNotificationsOn =>
      ref.read(settingsControllerProvider).valueOrNull?.notificationsEnabled ??
      true;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final step = _stop;
    final isAlarm = step == _Stop.alarms;
    final enabledInApp = ref.watch(
      settingsControllerProvider.select(
        (s) => s.valueOrNull?.notificationsEnabled ?? true,
      ),
    );
    final alarmLabel = !enabledInApp
        ? 'Открыть напоминания'
        : _access?.status == ReminderAccessStatus.ready
        ? 'Настройки напоминаний'
        : _requested && _access?.canOpenSettings == true
        ? 'Настройки Android'
        : step.action;
    return Scaffold(
      backgroundColor: c.surface,
      body: QDoneRouteMasthead(
        header: QDoneRouteHeading(
          'Экскурсия по QDone',
          sidebar: false,
          leading: IconButton(
            tooltip: 'Завершить экскурсию',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
        body: (_, top) => ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            18,
            top + 14,
            18,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            Semantics(
              liveRegion: true,
              header: true,
              label:
                  'Шаг ${_index + 1} из ${_Stop.values.length}. ${step.title}',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        for (int i = 0; i < _Stop.values.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 5),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  color: i <= _index ? c.primary : c.line,
                                ),
                                child: const SizedBox(height: 4),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Шаг ${_index + 1} из ${_Stop.values.length}',
                      style: type.labelLarge?.copyWith(color: c.subdued),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      step.title,
                      style: type.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(step.intro, style: type.bodyLarge),
            const SizedBox(height: 18),
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(step.icon, size: 28, color: c.primary),
                  const SizedBox(height: 10),
                  Text(
                    step.path,
                    style: type.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(step.practice, style: type.bodyMedium),
                  if (isAlarm && (!enabledInApp || _access != null)) ...[
                    const SizedBox(height: 8),
                    Text(
                      !enabledInApp
                          ? 'В QDone напоминания выключены. Вы можете включить их в настройках.'
                          : _access!.message,
                      style: type.bodyMedium,
                    ),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(_note!, style: type.bodyMedium),
                    ),
                  ],
                  const SizedBox(height: 12),
                  QDoneActionKey(
                    key: const ValueKey('tour-practice'),
                    primary: true,
                    label: isAlarm ? alarmLabel : step.action,
                    icon: step.icon,
                    onPressed: _busy ? null : _practice,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                QDoneActionKey(
                  key: const ValueKey('tour-next'),
                  label: step == _Stop.widget ? 'Завершить' : 'Дальше',
                  icon: step == _Stop.widget
                      ? Icons.check_rounded
                      : Icons.arrow_forward_rounded,
                  onPressed: _busy
                      ? null
                      : step == _Stop.widget
                      ? () => Navigator.of(context).maybePop()
                      : () => _move(_index + 1),
                ),
                if (_index > 0)
                  TextButton(
                    onPressed: _busy ? null : () => _move(_index - 1),
                    child: const Text('Шаг назад'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Вернуться к экскурсии: Меню → Экскурсия по QDone.',
              style: type.bodySmall?.copyWith(color: c.subdued),
            ),
          ],
        ),
      ),
    );
  }
}
