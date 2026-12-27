# QDone: точка входа для разработчиков и ИИ-агентов

Этот файл служит навигацией, а не заменой исходного кода. Перед правкой проверьте реальный HEAD, откройте указанный символ и найдите его тесты. После своей работы обновите затронутую строку и статус проверки. Интегратор обновляет общую карту и собирает отдельные заметки субагентов.

## Контекст и канонические источники

- Продукт: Android-first, Flutter/Dart, Drift/SQLite; Kotlin для системных функций, RemoteViews и локального помощника. Одна база для классического и нового интерфейсов.
- Рабочая ветка: `preview/qdone-0.6`; пакет `com.volkoweb.qdone.preview.v3`. Main остаётся прежней 0.5.12+62 (reference SHA `7a7f7881b4f11cda9a896bb55f84300a5bda84c8`).
- База текущей модернизации: Preview 10 (`7996f4d8da20e608c5006d368d95b3a46e3e0a9d`); номер кандидата проверять в `pubspec.yaml`.
- [Архитектура](docs/ARCHITECTURE_RU.md), [дизайн](docs/DESIGN_SYSTEM_RU.md), [сборка](docs/PREVIEW_GIT_WORKFLOW_RU.md), [приёмка](docs/RELEASE_READINESS_RU.md), [индекс документации](docs/README.md).

## Карта точек входа

| Область | Основные файлы и символы | Инварианты, проверка |
|---|---|---|
| Запуск / жизненный цикл | `lib/main.dart`, `lib/app/qdone_app.dart`, `lib/app/app_providers.dart`, `lib/app/day_rollover.dart` | Восстановление настроек, полночь, внешние действия. Разрешения не должны задерживать запуск базы. |
| Навигация | `lib/app/app_router.dart`, `lib/shared/components/qdone_shell.dart`, `qdone_sidebar.dart`, `qdone_destinations.dart` | Четыре ветви, состояние сохраняется, deep links имеют приоритет. Форма/ритм Wave из main, другие панели не регрессируют. |
| Стекло / стиль | `lib/core/widgets/qdone_feathered_glass.dart`, `qdone_route_masthead.dart`, `qdone_tap_feedback.dart`, `lib/core/theme/qdone_shape.dart` | Один ограниченный blur, плавный край, доступность, мягкий срез по CTA. |
| Задачи | `lib/features/tasks/presentation/pages/tasks_page.dart`, `widgets/task_card.dart`, `widgets/task_form_modal.dart`, `widgets/task_form_sheet.dart`, `controllers/tasks_controller.dart` | Дата/время/категория/приоритет/повтор, подзадачи и второй сигнал; showTaskTimePicker сохраняет циферблат и заменяет старые цифры при входе в цифровое поле. Просрочка только после следующей местной полуночи. |
| День / повторы | `lib/features/tasks/domain/services/recurrence_service.dart`, `task_calendar_service.dart`, `task_mutation_service.dart`, `presentation/widgets/daily_pulse_card.dart` | Запись факта выполнения слота, сверхплан и отмена; таймер уведомления не завершает задачу. |
| Хранение / импорт | `lib/features/tasks/data/database/qdone_database.dart`, `data/repositories/local_task_repository.dart`, `lib/features/settings/domain/qdone_backup.dart` | JSON v4, SQLite v2; старый 0.5.12 JSON проверяется до замены, не терять подзадачи. |
| Напоминания | `lib/core/notifications/notification_scheduler.dart`, `notification_service.dart`, `notification_background_worker.dart`, `reminder_permission_gate.dart`, `QDoneScheduleRepairReceiver.kt` | Разрешение показа и точный будильник независимо. Ночная доставка проверяется до открытия QDone, на телефоне. |
| Android-идентичность | `android/app/src/main/AndroidManifest.xml`, `MainActivity.kt`, `QDoneLauncherIcon.kt`, `RecentsIdentity.kt` | Рабочий стол, Recents, уведомление — отдельные поверхности ОС. Виджет и нормальный запуск должны читать один выбор. Не обещать управление кэшем OEM. |
| Виджет | `lib/features/home_widget/data/`, `presentation/`, `QDoneWidgetProvider.kt`, `QDoneWidgetRowsService.kt`, `WidgetInk.kt`, `WidgetRowActionActivity.kt` | Единственная БД, стабильные ID, прокручиваемый план, Фокус, прозрачность, контраст, обратная связь. |
| Настройки / заставка | `lib/features/settings/domain/user_settings.dart`, `presentation/pages/`, `lib/features/startup/` | Настройки устойчивы к перезапуску; изображение/кадр/фраза локально. |
| Календарь | `lib/features/calendar/presentation/` | Видимый период, маркеры повторов без фиктивных выполнений. |
| Экскурсия | `lib/features/onboarding/presentation/` | Настоящие элементы, Далее/Назад/Пропустить, не меняет данные само по себе. |
| KEEPER | `lib/features/assistant/domain/keeper_calendar.dart`, `keeper_russian_temporal.dart`, `keeper_explicit_step_edit.dart`, `keeper_explicit_note.dart`, `lib/features/assistant/domain/local_chat.dart`, `local_draft_engine.dart`, `presentation/local_assistant_page.dart`, `data/`, `AssistantProfileHost.kt` | Закрытый Lite: подписанные независимые релизы keeper-nlu-v1; для старых v0.9/v0.11 — точные исходные комплекты, не универсальный чат. Отдельная приватная установка, нет записи из текстового ответа; только явный тап по актуальной проверенной карточке или форме. Не публиковать веса и корпус. |

Все короткие Kotlin-имена в таблице относятся к `android/app/src/main/kotlin/com/example/flutter_to_do_list_app/`; файлы `presentation/widgets` в строках задач — к `lib/features/tasks/`. Для проверки ищите символ по `rg`, а не по историческому номеру строки.

## Preview 13: локальные расписания

[KEEPER_TEMPORAL_13_RU.md](docs/preview/KEEPER_TEMPORAL_13_RU.md) — чистый Dart, русские словесные часы и даты, проверяемые поправки и восстановление разрозненных фрагментов одной недели; неопределённая поправка атомарно удерживает и блокирует полный прежний снимок, защита от диапазонов/неоднозначности, прежний граф. `keeper_russian_temporal_test.dart` — 8 групп хостовых проверок; строгий анализ затронутых файлов чистый; полный Flutter-прогон и Android release unit tests пройдены. Main/подпись/веса не изменены.

[Внутренняя правка списка](docs/preview/KEEPER_STEP_EDIT_INTERNAL_RU.md): явная одиночная ADD/REMOVE/REPLACE только после UPDATE/CORRECT; уникальная полная цель, сохранение неизменённых полей, запрет записи без кнопки подтверждения. Четыре новых группы Dart дополнительно к восьми календарным. Номер кандидата не повышался.

[Описание черновика](docs/preview/KEEPER_DESCRIPTION_INTERNAL_RU.md): один доказанный маркер, literal quote mask; отдельная локальная provenance descriptionText/locationText в KeeperFields вне контракта модели. Пять новых групп DartVM; 12 предыдущих повторно пройдены. Без установки и публикации.

Проверка 27.12.2026 (исходник d8f5e776): `flutter analyze` без замечаний; `flutter test` 372/372; `:app:testReleaseUnitTest` 26/26; Preview 13 (0.6.0-preview.13+2069) собран Universal/ARM64/ARMv7/x86_64 с прежним Preview-сертификатом, без INTERNET; ORT и канал KEEPER присутствуют в закрытой сборке, веса и приватные ключи не включены. Реальная установка подписанного `KEEPER-Lite-v0.16-preview-signed.qkeeper` поверх v0.11 и откат не проверялись: файл v0.16 отсутствует на машине; проверены код и тесты независимости версии модели от APK. Физическая приёмка на устройстве отдельно.

## Приёмка

- `flutter analyze`, `flutter test`, проверочные скрипты в `docs/android-qa/`.
- Обязательное измерение: Huawei Pura 70 / P30 Pro и другой Android; чистая установка, перенос старых задач, ночной режим, повтор, второй сигнал, удаление из Recents, перезапуск телефона; на виджете сравнить время от тапа до DB/перерисовки, всё до открытия приложения.
- 74 задачи, все палитры, 0/62/100% прозрачности, большой шрифт, Reduce Motion, живой фон и стекло; частота кадров только по измерению, а не по скорости unit-теста.
- Кипер: проверка SHA и tokenizer parity, русский текст с правками и отрицаниями, без сети, несколько задач; любое текстовое подтверждение не записывает задачу; проверка и сохранение одной карточки.
- Приложение нельзя выпускать в main или объявлять 1.0.0 до реальной приёмки и явной команды владельца.

## Журнал изменений текущей итерации

Preview 11, 0.6.0-preview.11+2067, на основе тестирования Preview 10 владельцем:
- [Календарь Кипера и ввод времени](docs/preview/KEEPER_CALENDAR_INPUT_RU.md): KeeperCalendar, KeeperLiteModel, showTaskTimePicker, границы календаря, фокус цифрового поля.
- [Карточка чата](docs/preview/KEEPER_CHAT_11_RU.md): KeeperCardActions, KeeperReview, проверка ревизии, одна явная запись через штатный контроллер.
- [Установка и настройки](docs/preview/KEEPER_INSTALL_11_RU.md): отдельная страница, локальный импорт, официальные источники по утверждённой ссылке, внешний браузер.
- [Анимации](docs/preview/MOTION_11_RU.md): Interference Ribbons и KeeperThinkingIndicator, сохранение выбора, бюджет декоративного слоя.
- [Приёмка Preview 11](docs/preview/QA_PREVIEW11_RU.md): запрет INTERNET в release, календарные границы и физическая проверка.

Результат фактического прогона: [PREVIEW_11_RU.md](docs/android-qa/PREVIEW_11_RU.md), исходники 5170eaa: 342/342 Flutter, строгий анализ чистый, четыре APK собраны и проверены без INTERNET. Физическая приёмка отдельно.

## История Preview 10

Preview 10, 0.6.0-preview.10+2066; интеграция из шести областей. Смотрите актуальные узкие карты — в них символы и тесты:
- [Уведомления/иконки](docs/preview/NOTIFICATIONS_ICONS_NEXT_RU.md): NotificationScheduler, ReminderPermissionGate, ReminderTap, QDoneLauncherIcon. Ночная доставка не подтверждена физическим испытанием.
- [Виджет](docs/preview/WIDGET_NEXT_RU.md): TaskMutationService.onCommitted, WidgetCommitSignal, WidgetPublishQueue, QDoneWidgetProvider; свежая БД до публикации и осторожная работа с повторной галочкой.
- [Навигация](docs/preview/NAV_NEXT_RU.md): createAppRouter, UserSettings.startupPage, QDoneShell; восстановлена геометрия оригинальной «Волны», внешний URI сильнее стартовой настройки.
- [Интерфейс](docs/preview/UI_NEXT_RU.md): QDoneStartupSurface, DeveloperDetails, TaskFormAddAction и оптимизация DailyPulseCard.
- [Обновление частной модели Preview12](docs/preview/KEEPER_MODEL_UPDATE_12_RU.md): KeeperPack ([формат подписанных обновлений](docs/preview/KEEPER_SIGNED_PACK_RU.md), два прежних точных набора), KeeperInstall (ротация и восстановление), KeeperPlugin / KeeperInstallationProvider (реальная версия); PackUpgradeProbe, UI regression. Веса отдельно, main не менять.
- [Поведение чата: шапка и копирование](docs/preview/KEEPER_CHAT_11_RU.md): `QDoneRouteMasthead`, `ChatCopyAction`, `chat_chrome_test.dart`.
- [Черновик и явные списки Preview12](docs/preview/KEEPER_DIALOG_12_RU.md): KeeperLiteModel, KeeperFields, KeeperReview, KeeperExplicitSteps. Не пересчитывать историческую дату, не сохранять без названия или подтверждения.
- [Спектр анимации](docs/SPECTER_MOTION_RU.md): SpecterOrbInk, отдельный painter, движение и прозрачность в рамках короткого состояния ответа.
- [Кипер](docs/preview/KEEPER_INTEGRATION_NEXT_RU.md): KeeperBridge, KeeperLiteModel, KeeperFields, keeper_review.dart, закрытый нативный KeeperPlugin, KeeperTokens/Session/Pack. Публичный исходник содержит только код интеграции, веса отдельно. В мобильный Preview не перенесена вся Python-машина состояний.
- [Независимая приёмка](docs/preview/QA_NEXT_RU.md): сценарии и анализ трассы виджета. Исторический [отчёт Preview 9](docs/android-qa/PREVIEW_9_RU.md) не используется как подтверждение Preview 10.

Результат фактического прогона: [PREVIEW_10_RU.md](docs/android-qa/PREVIEW_10_RU.md), исходники cc484e8: 325/325 Flutter, строгий анализ без замечаний. Обновляйте проверенный SHA и отдельно статус платформенной приёмки после следующих прогонов.
