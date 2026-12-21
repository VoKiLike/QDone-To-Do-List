## QDone 0.6 Preview 1

Эта ветка собирает отдельное Android-приложение Preview. Обычный QDone не нужно удалять или заменять.

- [Ветка Git, обновления и подпись](docs/PREVIEW_GIT_WORKFLOW_RU.md)
- [Перенос задач из 0.5.12](docs/PHONE_0_5_12_TRANSFER_RU.md)
- [Проверка кандидата перед выпуском](docs/RELEASE_06_PREVIEW_RU.md)

# QDone

> Быстрый персональный планировщик на Flutter: задачи, календарь, повторения,
> локальные напоминания и Android-виджет без облачной зависимости.

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.10-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Version](https://img.shields.io/badge/version-0.5.3-29B37A?style=for-the-badge)
![Tests](https://img.shields.io/badge/tests-58%20passed-29B37A?style=for-the-badge)
![License](https://img.shields.io/badge/QBiX%20code-GPLv3-171717?style=for-the-badge)

**QDone** — русскоязычное кроссплатформенное приложение для личного
планирования от **QBiX**. Оно объединяет компактный список задач,
календарь, повторяющиеся дела, гибкие напоминания, локальное хранение и
нативный Android-виджет.

Версия **0.5.3+53** рассчитана на стабильную работу с большими списками:
задачи хранятся в SQLite через Drift, экран использует ленивые sliver-списки и
пагинацию, а системные уведомления ограничены безопасным глобальным бюджетом.

## Интерфейс и темы

В приложении доступны четыре самостоятельные палитры и системный режим.
Палитры построены на общих семантических токенах, поэтому поверхности,
текст, статусы, формы, кнопки и навигация сохраняют контролируемый контраст.

<table>
  <tr>
    <th>Графит</th>
    <th>Светлая</th>
    <th>Индиго</th>
    <th>Бирюза</th>
  </tr>
  <tr>
    <td><img src="docs/screenshots/theme_graphite.png" alt="Графитовая тема QDone" width="220"></td>
    <td><img src="docs/screenshots/theme_light.png" alt="Светлая тема QDone" width="220"></td>
    <td><img src="docs/screenshots/theme_indigo.png" alt="Индиго-тема QDone" width="220"></td>
    <td><img src="docs/screenshots/theme_turquoise.png" alt="Бирюзовая тема QDone" width="220"></td>
  </tr>
</table>

Выбор темы оформлен визуальными карточками. Отдельная системная карточка
автоматически следует светлому или тёмному режиму устройства.

<p align="center">
  <img src="docs/screenshots/theme_selector.png" alt="Выбор темы QDone" width="360">
</p>

Переключение палитры выполняет только единичную перестройку интерфейса. Новые
темы не добавляют фоновых процессов, изображений или тяжёлых blur-эффектов и
не создают постоянной нагрузки на FPS.

## Возможности

| Направление | Реализация |
| --- | --- |
| Задачи | приоритет, энергия, категория, описание, статусы, архив, восстановление, перенос и snooze |
| Компактный список | сворачиваемые карточки, быстрые действия, focus mode и ленивый `SliverList` |
| Календарь | видимый месяц и выбранный день без чтения всей базы |
| Повторения | ежедневно, еженедельно, ежемесячно, ежегодно, свои интервалы и несколько времён в день |
| Напоминания | локальные уведомления, exact/inexact fallback, автоматическое восстановление расписания |
| Виджет | нативный Android home widget на Kotlin, быстрые действия и синхронизация цветового акцента |
| Импорт и экспорт | актуальный backup-формат и совместимость со старыми JSON-файлами QDone |
| Брендинг | Orbitron для токенов `QDone`/`QDONE`, Onest для основного текста |

## Производительность

- Задачи хранятся в индексированной SQLite-базе через `drift`.
- Экран получает страницы по `50` записей через cursor pagination.
- Карточки создаются только для видимой области списка.
- Календарь, статистика, история и виджет используют ограниченные SQL-запросы.
- Для карточек применён `RepaintBoundary`; тяжёлые тени и blur убраны из
  прокручиваемых элементов.
- Тестовая база из `10 000` задач не загружается целиком в дерево виджетов.

## Уведомления

`NotificationScheduler` поддерживает ограниченное и идемпотентное расписание:

- не более `48` ожидающих системных alarms на всё приложение;
- горизонт планирования — `30` дней;
- максимум `4` ближайших события для одной задачи;
- `exactAllowWhileIdle` используется только при наличии Android-разрешения;
- без exact-разрешения применяется автоматический `inexactAllowWhileIdle`;
- расписание сверяется после изменения задачи, при запуске приложения,
  возврате из фона и каждые `12` часов через WorkManager.

При обновлении со старой версии устаревшие alarms очищаются и создаются заново
в пределах бюджета. Это предотвращает ошибку Android
`Maximum limit of concurrent alarms 500 reached`.

## Данные и совместимость

Основные таблицы Drift:

- `tasks`;
- `reminders`;
- `notification_schedule`;
- `metadata`.

Настройки приложения и компактный payload Android-виджета остаются в
`SharedPreferences`.

При первом запуске новой архитектуры QDone транзакционно переносит старые
данные `qdone.tasks.v1` из `SharedPreferences` в SQLite. Исходный JSON удаляется
только после успешной проверки количества записей. При ошибке импорт
откатывается, а исходные данные сохраняются.

Экспортированные старыми версиями JSON-файлы поддерживаются. Устаревшее поле
`notificationIds` принимается для совместимости, но новое расписание
уведомлений строится независимо от него. Перед импортом проверяются версия
схемы и дублирующиеся идентификаторы задач.

## Архитектура

```text
lib/
  app/                 providers, router, root widget
  core/                theme tokens, notifications, Drift database, shared UI
  features/
    tasks/             domain, repositories, recurrence, use cases, paged UI
    calendar/          limited calendar queries and presentation
    settings/          preferences, backup/import/export and menu UI
    home_widget/       Android widget synchronization contracts
  shared/              shell, components, extensions and common models
```

Feature-модули не зависят от представления друг друга. Настройки, база задач,
scheduler уведомлений и Android-виджет синхронизируются через отдельные
контракты и сервисы.

## Стек

- `flutter_riverpod` — состояние и dependency wiring.
- `go_router` — навигация.
- `drift`, `drift_flutter` — SQLite, миграции и реактивные запросы.
- `shared_preferences` — настройки и компактные платформенные payload.
- `flutter_local_notifications`, `timezone`, `flutter_timezone` — локальные
  уведомления и часовые пояса.
- `workmanager` — периодическое восстановление расписания.
- `home_widget` — мост между Flutter и Android-виджетом.
- `table_calendar` — календарный интерфейс.
- `flutter_animate` — короткие контролируемые анимации.

## Быстрый старт

```bash
flutter pub get
flutter run
```

Android debug-сборка:

```bash
flutter build apk --debug
```

Для установки параллельно с основной QDone (без переноса её локальных данных) используйте отдельную тестовую сборку:

```bash
ORG_GRADLE_PROJECT_qdonePreview=true flutter build apk --debug --target-platform android-arm64
```

Для PowerShell сначала задайте `$env:ORG_GRADLE_PROJECT_qdonePreview='true'`, затем вызовите `flutter build apk --debug --target-platform android-arm64`. Пакет `com.volkoweb.qdone.preview`, название на устройстве **QDone Preview**. Не используйте отладочную подпись для публикации.

На обычном старте открываются задачи без обязательной заставки. При желании в **Меню → Экран запуска → Выбрать фон** можно добавить личное фото. Оно отображается четыре секунды после декодирования; кнопка **Пропустить** открывает задачи раньше. Системное сокращение анимации отключает движение знака.

## Проверка качества

```bash
flutter analyze
flutter test
flutter build apk --debug
git diff --check
```

Проверка исходного релиза `0.5.3+53` до изменений QBiX (исторические результаты, не приёмка текущего Preview):

- `flutter analyze` — без замечаний;
- `58` автоматических тестов — пройдены;
- Android debug APK — собран и установлен на эмулятор;
- протестированы scheduler, миграция старых данных, backup-совместимость,
  Kotlin-виджет, темы и ленивый список на `10 000` задач.

## Статус платформ

Основная приёмка текущего релиза ориентирована на Android. iOS продолжает
собираться, но отдельная platform-specific проверка уведомлений и фонового
расписания запланирована позднее.

На Huawei/HarmonyOS может потребоваться вручную разрешить уведомления, точные
будильники, autostart и фоновую активность для QDone. После обновления
рекомендуется один раз открыть приложение, чтобы расписание уведомлений было
восстановлено.

## English

**QDone** is a Russian-first Flutter personal planning app by
**QBiX**. Version `0.5.3+53` provides Drift/SQLite persistence,
cursor-paginated task lists, bounded Android notification scheduling, legacy
JSON import compatibility, a native Kotlin home widget and four
contrast-controlled interface palettes.

## Лицензия

Проект распространяется по лицензии GPL-3.0-only. Подробности в [LICENSE.md](LICENSE.md).
