# Документация QDone 1.0.5

Начните с [главной страницы проекта](../README.md). Раздел актуален для стабильного выпуска QDone 1.0.5+68 (`com.qbix.qdone`). Инструкции закрытых Preview-итераций удалены из текущего дерева и доступны только в истории Git; Preview-ветка `preview/qdone-0.6` остаётся отдельной ветвью разработки с пакетом `com.volkoweb.qdone.preview.v3`.

[Правила для агентов](../AGENTS.md) · [Точка входа в актуальную архитектуру](../AGENT_ENTRYPOINT_RU.md).

| Раздел | Содержание |
|---|---|
| [Архитектура](ARCHITECTURE_RU.md) · [Дизайн-код](DESIGN_SYSTEM_RU.md) | Карта данных, Flutter/Kotlin, жизненный цикл, интерфейс, шрифты и ресурсы |
| [Сборка и выпуск](BUILD_RELEASE_RU.md) | Production-подпись и сертификат, скрипты сборки и проверки APK |
| [Переход на Android ID QBiX](ANDROID_QBIX_MIGRATION_RU.md) | Новый ID `com.qbix.qdone`, внешний экспорт/импорт, сохранение старой установки до проверки, обновлённые release-скрипты |
| [Перенос из QDone 0.5.12+62](PHONE_0_5_12_TRANSFER_RU.md) | Историческая инструкция для старого ID `com.volkoweb.qdone`: экспорт/импорт JSON, ограничения истории 0.5.12 |
| [KEEPER Lite](KEEPER_LITE_RU.md) · [Локальный помощник](LOCAL_ASSISTANT_RU.md) · [Контракт черновика](KEEPER_TASK_DRAFT_P1_RU.md) · [Извлечение полей](KEEPER_SOURCE_FIELDS_RU.md) | Формат подписанного `.qkeeper`, установка модели 0.16/0.9/0.11 и отдельно подписанной 0.19, откат, приватность, быстрая запись и черновики |
| [Голосовой ввод QBiX Voice Spectrum](VOICE_SPECTRUM_RU.md) | Диктовка, нативный мост TinyASR, живой текст и границы приватности |
| [Календарные запросы KEEPER](KEEPER_TASK_QUERIES_RU.md) · [Группа задач](KEEPER_BATCH_RU.md) | Фактический план, просроченные задачи и отдельные карточки для 2–5 задач; подтверждение каждой и предупреждение о совпадении времени |
| [Управление сохранёнными задачами KEEPER](KEEPER_SAVED_ACTIONS_RU.md) | Локальный поиск, явный выбор, проверка и отдельное подтверждение конкретной операции |
| [Архитектура напоминаний](android-reminders-v3.md) · [Права Android](android-qa/REMINDER_PERMISSION_RU.md) · [Виджет и иконки](android-qa/WIDGET_IDENTITY_062_RU.md) | Разрешения, доставка, внешние действия и ограничения лаунчера |
| [План дня](day-plan.md) · [Повторы](recurrence-policy.md) · [Подзадачи](subtasks.md) · [Детали задачи](task-details.md) · [Метки статусов](task-status-visuals.md) | Просрочка, история, календарные слоты, чек-лист и состояния без цвета |
| [Экран от края до края](android-qa/EDGE_TO_EDGE_RU.md) · [Стекло и частота кадров](android-qa/FROST_PERFORMANCE_RU.md) · [Экскурсия и виджет](android-qa/SPOTLIGHT_AND_WIDGET_RU.md) | Системные отступы, эффекты, ручная приёмка и воспроизводимый замер |
| [Проверка Android APK](android-qa/ANDROID_QA.md) | `apksigner`, `inspect-apk.py`, `verify-release.ps1`, `adb install` на тестовом устройстве |
| [Анимация Specter](SPECTER_MOTION_RU.md) · [Лицензии иконок](material-icons/NOTICE.md) · [Бренд](../tool/brand/README.md) | Спектр анимации, лицензии активов и происхождение бренда |
| [Скриншоты 1.0.0](screenshots/1.0.0) · [Видео-демонстрация](media/QDone-Showcase.mp4) | Материалы, предоставленные владельцем для выпуска 1.0.0 |

[Проверочные инструменты](android-qa) содержат команды сравнения резервных копий, проверки ресурсов виджета и APK. [Уведомления о лицензиях иконок](material-icons/NOTICE.md) и [происхождение бренда](../tool/brand/README.md) относятся к соответствующим активам.

## Архив

Исторические материалы сохранены в Git. В текущем дереве остаются [заметка о релизе 1.0.5](releases/v1.0.5.md), [заметка о релизе 1.0.4](releases/v1.0.4.md), [заметка о релизе 1.0.3](releases/v1.0.3.md), [заметки о релизе 0.5.3](releases/v0.5.3.md) и [старые кадры тем](screenshots). Хронология всех изменений — [CHANGELOG.md](../CHANGELOG.md).
