# QDone: точка входа для разработчиков и ИИ-агентов

Этот файл служит навигацией, а не заменой исходного кода. Перед правкой проверьте реальный HEAD, откройте указанный символ и найдите его тесты. После своей работы обновите затронутую строку и статус проверки. Интегратор обновляет общую карту и собирает отдельные заметки субагентов.

## Контекст и канонические источники

- Продукт: Android-first, Flutter/Dart, Drift/SQLite; Kotlin для системных функций, RemoteViews, уведомлений и локального движка KEEPER Lite. Одна база для классического и нового интерфейсов.
- **Стабильный выпуск:** QDone `1.0.2+65`, пакет `com.volkoweb.qdone`, `versionCode` `65` (Universal) / `2065` (ARM64 split), production-сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (тот же ключ, что у 1.0.0); GPL-3.0-only. Патч KEEPER Lite поверх `1.0.1` в `main`, аннотированный тег `v1.0.2`.
- **Следующий production ID:** `com.qbix.qdone`, отдельная установка от 1.0.0–1.0.2 (`com.volkoweb.qdone`), прежняя подпись. Namespace и имена Android-компонентов намеренно остаются `com.volkoweb.qdone`. [Миграция JSON v4](docs/ANDROID_QBIX_MIGRATION_RU.md): старый QDone не удаляется до проверки новой установки; модель/чаты/файлы/разрешения Android не переносятся автоматически. Для новых APK — [tooling/build_release.ps1](tooling/build_release.ps1) и [verify-release.ps1](docs/android-qa/verify-release.ps1).
- **Архив прежнего main:** ветка `archive/qdone-0.5.12` и тег `v0.5.12` на `7a7f7881b4f11cda9a896bb55f84300a5bda84c8` (0.5.12+62).
- **Preview-ветка:** `preview/qdone-0.6` сохранена отдельно для будущей разработки; её пакет `com.volkoweb.qdone.preview.v3` и подпись не являются production-сборкой QDone 1.0.2.
- **Обновление 1.0.1 → 1.0.2:** совместимо по пакету, production-сертификату и versionCode (65 / 2065), выполняется поверх 1.0.1 и 1.0.0 без удаления и сохраняет базу, настройки и установленную модель. **Обновление поверх 0.5.12/Preview невозможно:** ключ 1.0.0 имеет другой сертификат; перенос данных — только экспортом/импортом JSON, см. [PHONE_0_5_12_TRANSFER_RU.md](docs/PHONE_0_5_12_TRANSFER_RU.md).
- [Архитектура](docs/ARCHITECTURE_RU.md), [дизайн](docs/DESIGN_SYSTEM_RU.md), [сборка и выпуск](docs/BUILD_RELEASE_RU.md), [приёмка](docs/RELEASE_READINESS_RU.md), [KEEPER Lite](docs/KEEPER_LITE_RU.md), [индекс документации](docs/README.md).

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
| KEEPER Lite | `lib/features/assistant/domain/keeper_calendar.dart`, `keeper_russian_temporal.dart`, `keeper_explicit_step_edit.dart`, `keeper_explicit_note.dart`, `keeper_task_attributes.dart`, `keeper_reminder_spec.dart`, `keeper_repeat_spec.dart`, `keeper_repeat_anchor.dart`, `keeper_source_title.dart`, `keeper_source_category.dart`, `keeper_fields.dart`, `lib/features/assistant/domain/local_chat.dart`, `local_draft_engine.dart`, `presentation/local_assistant_page.dart`, `data/`, `android/app/src/keeperOn/java/**`, `android/app/src/main/kotlin/com/example/flutter_to_do_list_app/AssistantProfileHost.kt` | Офлайн-разбор текста, не универсальная LLM. В APK входят ONNX Runtime и канал `qdone/keeper_lite_09`, но не веса. `KeeperPack` принимает подписанные `QKEEPER-SIGNED-1` (проверен 0.16) и точные старые комплекты 0.9/0.11; `KeeperInstall` — staging/откат. Приложение выделяет явно заданные приоритет, энергию, повторы и напоминания до вызова модели, переносит их в типизированный черновик/форму; контракт модели не меняется. Общая валидация срока/повторов: `recurrence_draft_validation.dart`. Явные фрагменты названия, описания, места, категории и подзадач защищены от неверного переноса в другие поля. См. [контракт черновика](docs/KEEPER_TASK_DRAFT_P1_RU.md) и [извлечение полей](docs/KEEPER_SOURCE_FIELDS_RU.md). Неприменённая поправка сохраняет предыдущие поля и не блокирует явное редактирование; пауза/отказ требуют отдельного возобновления. Запись только через явный тап по актуальной проверенной карточке или форме; текст «да» не сохраняет. Не публиковать веса, ключи и корпус. |
| KEEPER: календарные запросы и группа задач | `domain/keeper_task_query.dart`, `data/keeper_task_query_service.dart`, `domain/keeper_batch.dart`, `domain/local_chat.dart`, `presentation/local_assistant_page.dart`, `keeper_card_actions.dart`, `task_mutation_service.dart` | Запросы к фактическому календарю только на чтение, без передачи записей в модель; ответ не подменяет актуальный черновик. Явная группа из 2–5 задач создаёт отдельные карточки с номером и стабильным идентификатором записи; каждую сохраняет пользователь. Поправка группы адресуется по номеру, совпадающий срок — предупреждение, не интервал. [Запросы](docs/KEEPER_TASK_QUERIES_RU.md) · [Группы](docs/KEEPER_BATCH_RU.md). |
| Сборка / выпуск | `tooling/build_release.ps1`, `docs/android-qa/verify-release.ps1`, `docs/android-qa/inspect-apk.py`, `android/app/build.gradle.kts`, `pubspec.yaml` | `QDONE_RELEASE_*` обязательны для production; KEEPER Lite включается `--android-project-arg=qdoneKeeperLite=true`; Preview-флаги запрещены; release без INTERNET; метка `QDone`; веса и ключи не в APK. |

Все короткие Kotlin-имена в таблице относятся к `android/app/src/main/kotlin/com/example/flutter_to_do_list_app/` (кроме `Keeper*` в `src/keeperOn`); файлы `presentation/widgets` в строках задач — к `lib/features/tasks/`. Для проверки ищите символ по `rg`, а не по историческому номеру строки.

## Состояние проверки 1.0.2 (27.12.2026)

- Патч импортирован из `QDone-main-keeper-priority1-final.bundle` (SHA-256 `7910169eb20d3acaa16129497574826b2e01b2a9accdf1d3b8375a197324bafb`): fast-forward `72e2263098e2800d29ddfb3fba54aa049ed09fa4` → `a14b6ea78881af4aae30f026b231a26acfacc4ce` с проверкой `git bundle verify`. Модель и веса KEEPER Lite 0.16 не менялись; лицензия GPL-3.0-only и README сохранены.
- `flutter analyze` — без замечаний; `flutter test` — 524 passed, 1 skipped (`All tests passed`); `:app:testReleaseUnitTest -PqdoneKeeperLite=true` — 26/26, 0 failures.
- `QDone-1.0.2-universal.apk` (123 087 602 байта, код `65`, SHA-256 `45fe34303a9282a2a9ad00d749420575035ee02a053bf888ecda0d1aaff41c90`) и `QDone-1.0.2-arm64-v8a.apk` (43 809 373 байта, код `2065`, SHA-256 `30f5eefd285b40542ca02ccf343ce1f182bb8ecf7d3c224bf8d98d44b699eacb`); проверены `apksigner` и `inspect-apk.py`: `com.volkoweb.qdone`, `1.0.2`, метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, `INTERNET` отсутствует, ONNX Runtime и канал KEEPER присутствуют, веса/`.qkeeper`/ключи не включены, подпись `48932ef2…019631`. Итоги — в `dist/qdone-1.0.2/SHA256SUMS.txt` и [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md).

## Проверка 1.0.1 (27.12.2026, история)

- Патч импортирован из `QDone-main-keeper-patch-from-1.0.0.bundle` (SHA-256 `44f96f4e…14e2b`): fast-forward `623b5f7d…` → `0eb0d6c0…` с проверкой `git bundle verify`; финальный коммит с версией/документацией и тег `v1.0.1` — в Git.
- `flutter analyze` — без замечаний; `flutter test` — 387 passed, 1 skipped (`All tests passed`); `:app:testReleaseUnitTest -PqdoneKeeperLite=true` — 26/26, 0 failures.
- `QDone-1.0.1-universal.apk` (122 464 886 байт, код `64`, SHA-256 `7b72d1712d3f5839374f07ae8c5ea4be4df24cc86917b8242b273e1651a03991`) и `QDone-1.0.1-arm64-v8a.apk` (43 678 177 байт, код `2064`, SHA-256 `53909087336984703ce0f582bbc4fe397d0c36d91175cfd8543a0fc794a8de5c`); проверены `apksigner` и `inspect-apk.py`: `com.volkoweb.qdone`, `1.0.1`, метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, `INTERNET` отсутствует, ONNX Runtime и канал KEEPER присутствуют, веса/`.qkeeper`/ключи не включены, подпись `48932ef2…019631`. Итоги — в `dist/qdone-1.0.1/SHA256SUMS.txt` и [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md).

## Проверка 1.0.0 (27.12.2026, история)

Проверка выполнена на ветке `release/1.0.0` (база Preview 13 `9d184ad`; итоговый коммит и тег `v1.0.0` — в Git):

- `flutter analyze` — без замечаний; `flutter test` — 371 passed, 1 skipped (`All tests passed`).
- Android release unit tests: `.\gradlew.bat :app:testReleaseUnitTest -PqdoneKeeperLite=true` — 26/26, 0 failures.
- KEEPER host-проверка: подписанный пакет `0.16` распакован и проверен; обновление 0.9 → 0.16, восстановление после сбоя, откат, очистка `previous` прошли; повреждённый пакет отклонён; версия приложения в проверке модели не участвует.
- APK: `QDone-1.0.0-universal.apk` (122 284 662 байт, код `63`) и `QDone-1.0.0-arm64-v8a.apk` (43 547 101 байт, код `2063`); `com.volkoweb.qdone`, `1.0.0`, метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`; `INTERNET` отсутствует; ONNX Runtime и канал KEEPER присутствуют; веса, `.qkeeper` и приватные ключи не включены; подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`. SHA-256 APK — в `dist/qdone-1.0.0/SHA256SUMS.txt` и [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md).

## Проверка патча KEEPER после 1.0.0 (27.12.2026)

- Код проверен на `cb2fb608a4c28dc8fa4867ff4b3e7d26a2124db0` (поверх production main `623b5f7`); `flutter analyze` чисто, `flutter test` 387 passed, 1 skipped. Для Linux-хостовых тестов применён локальный тестовый hook к точному upstream-бинарнику SQLite 3.3.2, проверенному по SHA-256; production pubspec не изменён.
- Точки входа тестов: `keeper_task_attributes_test.dart`, `keeper_draft_recovery_test.dart`, `keeper_recovery_save_acceptance_test.dart` в `test/features/assistant/`. Независимая проверка с реальной подписанной 0.16, ONNX Runtime 1.22 в Java и Dart/Flutter: 12 новых сценариев, исходный main 2/12, патч 11/12; в двух сценариях UI → SQLite до явного сохранения 0 записей, после — ровно одна. Это узкие проверки патча, не общая точность модели.
- Ограничение: произвольный порядок слов в параметрах по-прежнему может потребовать отдельного уточнения или ручного редактирования; неприменённое уточнение не должно стирать черновик. Android Gradle unit tests (26/26) и production-сборка 1.0.1 проверены.

## Приёмка

- `flutter analyze`, `flutter test`, Android unit tests и проверочные скрипты в `docs/android-qa/`; для изменений KEEPER — профильные Flutter-тесты; отдельные проверки весов/пакетов выполняются только по конкретному запросу.
- Ручная приёмка владельцем (не задача сборочного агента): Huawei Pura 70 / P30 Pro и другой Android; обновление 1.0.1 → 1.0.2 без удаления с сохранением базы и модели 0.16, чистая установка 1.0.2, перенос из 0.5.12 через экспорт/импорт, ночной режим, повтор, второй сигнал, удаление из Recents, перезапуск телефона; на виджете сравнить время от тапа до DB/перерисовки до открытия приложения.
- 74 задачи, все палитры, 0/62/100% прозрачности, большой шрифт, Reduce Motion, живой фон и стекло; частота кадров только по измерению.
- Кипер: установка подписанного `.qkeeper` 0.16 через системный выбор файла, русский текст с правками и отрицаниями, без сети, несколько задач; задача с приоритетом/энергией, уточнение, нераспознанная реплика, редактирование, однократное сохранение; текстовое подтверждение и отказ без нажатия «Сохранить» не записывают задачу; откат на прежний комплект.
- Перед публикацией на устройства пользователей пройти [чек-лист приёмки](docs/RELEASE_READINESS_RU.md) и зафиксировать commit/тег, сертификат и модель устройств.

## История разработки

Устаревшие инструкции Preview-итераций (Preview 3–13) удалены из актуального дерева документации и доступны в истории Git. Действующие контракты и ограничения KEEPER сведены в [KEEPER_LITE_RU.md](docs/KEEPER_LITE_RU.md); сборка и проверка 1.0.2 — в [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md). Хронология изменений — [CHANGELOG.md](CHANGELOG.md).
