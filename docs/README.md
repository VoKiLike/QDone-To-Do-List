# Документация QDone

Начните с [главной страницы проекта](../README.md). Эта ветка готовит Android-кандидат; номера версий и отчёты отдельных итераций ниже не меняют статус v1.0.0.

## Рабочие документы

[Правила для агентов](../AGENTS.md) · [Точка входа в актуальную архитектуру](../AGENT_ENTRYPOINT_RU.md).

[Текущие результаты проверки Preview 10](android-qa/PREVIEW_10_RU.md). История: [результаты проверки Preview 9](android-qa/PREVIEW_9_RU.md). Текущий план: [уведомления/иконки](preview/NOTIFICATIONS_ICONS_NEXT_RU.md) · [навигация](preview/NAV_NEXT_RU.md) · [интерфейсы](preview/UI_NEXT_RU.md) · [закрытый Кипер Lite](preview/KEEPER_INTEGRATION_NEXT_RU.md) · [протокол QA](preview/QA_NEXT_RU.md).

| Раздел | Содержание |
|---|---|
| [Архитектура](ARCHITECTURE_RU.md) · [Дизайн-код](DESIGN_SYSTEM_RU.md) | Карта данных, Flutter/Kotlin, жизненный цикл, интерфейс, шрифты и ресурсы |
| [Сборка](PREVIEW_GIT_WORKFLOW_RU.md) · [Приёмка перед выпуском](RELEASE_READINESS_RU.md) · [Экскурсия и виджет Preview 9](android-qa/SPOTLIGHT_AND_WIDGET_RU.md) | Preview-ветка, подпись, контрольные сценарии, условия остановки |
| [Перенос из 0.5.12](PHONE_0_5_12_TRANSFER_RU.md) · [Испытания миграции](android-qa/ACCEPTANCE_62_RU.md) | Что попадает в JSON, что останется на старом телефоне и как сравнить две копии |
| [Напоминания](android-reminders-v3.md) · [Права Android](android-qa/REMINDER_PERMISSION_RU.md) · [Проверка виджетов и иконок](android-qa/WIDGET_IDENTITY_062_RU.md) | Разрешения, доставка, внешние действия и ограничения лаунчера |
| [Android-виджет: новые состояния и точки входа](preview/WIDGET_NEXT_RU.md) | SQLite → перерисовка, рабочий alias, общая шкала прозрачности и мягкая отметка |
| [План дня](day-plan.md) · [Повторы](recurrence-policy.md) · [Подзадачи](subtasks.md) | Просрочка, история, календарные слоты и модель чек-листа |
| [Полноэкранная задача](task-details.md) · [Метки статусов](task-status-visuals.md) | Что показываем в деталях и как отличить состояния без цвета |
| [Экран от края до края](android-qa/EDGE_TO_EDGE_RU.md) · [Стекло и частота кадров](android-qa/FROST_PERFORMANCE_RU.md) | Системные отступы, недорогие эффекты и воспроизводимый замер |
| [Локальный помощник](LOCAL_ASSISTANT_PREVIEW_RU.md) · [Пилот локальных моделей](preview/LOCAL_MODEL_PILOT_RU.md) · [Новые кандидаты](preview/LOCAL_MODEL_CANDIDATES_RU.md) | Реально доступный сценарий отдельно от экспериментов с весами |

[Проверочные инструменты](android-qa) содержат команды сравнения резервных копий и проверки APK. [Уведомления о лицензиях иконок](material-icons/NOTICE.md) и [происхождение бренда](../tool/brand/README.md) относятся к соответствующим активам.

## Архив решений и старых проверок

Здесь сохраняется история; не берите отсюда номер APK, статус тестов, имя пакета или инструкции подписи для текущего кандидата.

* [Релиз 0.5.3](releases/v0.5.3.md) и [исторические кадры](screenshots).
* [Preview V3](PREVIEW_V3_RU.md), [его оптимизации](PERFORMANCE_V3.md), [старый протокол Android QA](android-qa/ANDROID_QA.md).
* [0.6 Preview 1](RELEASE_06_PREVIEW_RU.md), [Preview 2](RELEASE_06_PREVIEW2_RU.md), [приёмка Preview 7](android-qa/PREVIEW_7_RU.md) и [результаты Preview 8](android-qa/PREVIEW_8_RU.md).
* [Хронология последующих изменений](../CHANGELOG.md). PNG и JSON в [preview](preview) — артефакты соответствующих итераций, а не доказательство новой проверки на телефоне.
