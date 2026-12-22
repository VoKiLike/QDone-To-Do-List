import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Real control identities. No layout observers, tickers or subscriptions when
/// the guide is closed. Separate inline/route marks avoid offstage collisions.
enum TourTarget {
  add,
  name,
  plan,
  dock,
  burger,
  permission,
  settingsLink,
  palette,
  navStyle,
  widgetMode;

  GlobalKey get key => _keys[this]!;
  static final _keys = {
    for (final t in values) t: GlobalKey(debugLabel: 'tour-${t.name}'),
  };
}

enum TourStop {
  add(
    '/tasks',
    TourTarget.add,
    'Новая задача',
    'Здесь начинается задача. Нажмите на плюс или «Далее», чтобы открыть настоящую форму.',
  ),
  name(
    '/tasks',
    TourTarget.name,
    'Название задачи',
    'Коротко напишите, что сделать. Нажмите на поле для ввода и выхода из экскурсии; «Далее» закроет пустую форму.',
  ),
  plan(
    '/tasks',
    TourTarget.plan,
    'План дня',
    'Здесь видно, сколько задач из плана уже выполнено. Задачи, выполненные сверх плана, считаются отдельно.',
  ),
  navigation(
    '/tasks',
    TourTarget.dock,
    'Навигация',
    'Здесь переключаются задачи, календарь, помощник и меню. В боковом режиме их открывает кнопка ☰.',
  ),
  permission(
    '/menu/reminders',
    TourTarget.permission,
    'Доступ к уведомлениям',
    'Нажимайте выделенную кнопку, только если хотите включить напоминания. «Далее» не запрашивает разрешение Android.',
  ),
  customize(
    '/menu',
    TourTarget.settingsLink,
    'Где менять оформление',
    'В меню откройте «Кастомизация». Там живут палитры, навигация, иконка и заставка.',
  ),
  palette(
    '/menu/customization',
    TourTarget.palette,
    'Палитра',
    'Попробуйте нажать на образец: это настоящий выбор темы. Если менять цвет не хотите, нажмите «Далее».',
  ),
  navStyle(
    '/menu/customization',
    TourTarget.navStyle,
    'Своя навигация',
    'Выберите вид нижней панели или боковое меню. Меняется только оформление, не ваши задачи.',
  ),
  widgetMode(
    '/menu/widget',
    TourTarget.widgetMode,
    'Виджет Android',
    '«План» показывает список задач, «Фокус» оставляет одну. Ниже можно отрегулировать прозрачность и состав списка.',
  );

  const TourStop(this.path, this.target, this.title, this.text);
  final String path, title, text;
  final TourTarget target;
  bool get live =>
      this == permission ||
      this == palette ||
      this == navStyle ||
      this == widgetMode;
}

final liveTourProvider = StateProvider<TourStop?>((_) => null);
void backInTour(WidgetRef ref) {
  final step = ref.read(liveTourProvider);
  if (step != null) {
    ref.read(liveTourProvider.notifier).state = step.index == 0
        ? null
        : TourStop.values[step.index - 1];
  }
}

/// Only intercept system Back during a guide. No extra Navigator route, so the
/// surface below the spotlight and its native sheet stay the actual QDone UI.
class TourBackScope extends ConsumerWidget {
  const TourBackScope({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (ref.watch(liveTourProvider.select((s) => s != null)))
        BackButtonListener(
          onBackButtonPressed: () async {
            if (ref.read(liveTourProvider) == null) return false;
            backInTour(ref);
            return true;
          },
          child: const SizedBox.shrink(),
        ),
    ],
  );
}
