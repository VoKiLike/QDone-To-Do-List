<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="QDone" width="104">

# QDone v1.0.5 · QBiX Team

**Офлайн-планировщик задач для Android**

Задачи, подзадачи, календарь, напоминания, Android-виджет и локальный помощник KEEPER Lite — без сети и сервисов Google.

![Android 7.0+](docs/badges/android.svg)
![Flutter](docs/badges/flutter.svg)
![Offline](docs/badges/offline.svg)
![KEEPER Lite](docs/badges/keeper-lite.svg)
![GPLv3 for QBiX code](docs/badges/gplv3.svg)
![Version](docs/badges/version.svg)

[Скачать APK](https://github.com/VoKiLike/QDone-To-Do-List/releases) · [Документация](docs/README.md) · [QBiX Team](https://qbixteam.ru/)

<p>
  <img src="docs/screenshots/1.0.0/01-home-indigo.png" alt="QDone — главный экран" width="280">
  <img src="docs/screenshots/1.0.0/10-keeper-draft.png" alt="QDone — черновик KEEPER Lite" width="280">
</p>

</div>

## Что нового в 1.0.5

- **Точный заголовок:** KEEPER Lite сохраняет точное название без лишних разговорных вводных и осторожно объединяет соседние распознанные фрагменты одного названия.
- **Черновики и списки:** корректнее определяется граница нумерованного списка перед отдельной датой или временем; явная категория, расход энергии «по энергии» и допустимые исправления подзадач обрабатываются с сохранением защиты от несогласованных полей.
- **Без изменений:** подтверждение записи, валидация даты и времени, отрицания и защита от устаревших черновиков сохранены. Улучшены не все сценарии: при сомнении KEEPER Lite попросит уточнить данные.
- **Совместимость:** production-подпись, `com.qbix.qdone` и внутренний namespace прежние; QDone 1.0.5 устанавливается поверх 1.0.4 без удаления. Модель KEEPER Lite 0.19, подписанная QBiX, устанавливается отдельно через `.qkeeper` и в APK не входит.

## QDone в действии

https://github.com/user-attachments/assets/68295565-d8d7-44eb-81b2-92ee3e3591e5

Видео-демонстрация также доступна в репозитории: [QDone-Showcase.mp4](docs/media/QDone-Showcase.mp4).

## Возможности

| Возможность | Что делает QDone |
|---|---|
| Задачи | Срок, время, категория, приоритет, повторения, архив, выполнение и отмена, история выполнения. Просрочка считается по местному календарному дню. |
| Подзадачи | До 15 пунктов с собственными отметками. Отметка подзадачи не завершает родительскую задачу. |
| Календарь | Месячная сетка с маркерами задач, повторений и выполненных дел. |
| Напоминания | Локальные системные уведомления, включая второй сигнал. Показ уведомлений и точные будильники настраиваются отдельно. |
| Android-виджет | «План» и «Фокус», прокрутка по строкам, палитра и прозрачность, до 100 задач и действия прямо с рабочего стола. |
| Оформление | Современный и классический интерфейсы на одной базе; палитры Индиго, Бирюза, Графит, QBiX и системная; «Волна», «Линия», «Клавиши», «Стекло» и боковая панель; фоны «Сетка», «Сияние», «Течения», «Переплетение». |
| KEEPER Lite | Офлайн-разбор русской фразы в черновик задачи, запросы к расписанию, группы из 2–5 задач и отдельное подтверждение действий над сохранёнными задачами. ONNX Runtime входит в APK, веса устанавливаются отдельно из подписанного `.qkeeper`: стабильный комплект 0.16, закреплённые 0.9/0.11 и подписанная QBiX 0.19. |
| Приватность | Данные хранятся на телефоне; release-APK не запрашивает `INTERNET` и работает без сервисов Google. |

## Четыре палитры

| Индиго | Бирюза | Графит | QBiX |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/1.0.0/01-home-indigo.png" alt="Главный экран · Индиго" width="180"> | <img src="docs/screenshots/1.0.0/02-home-turquoise.png" alt="Главный экран · Бирюза" width="180"> | <img src="docs/screenshots/1.0.0/03-home-graphite.png" alt="Главный экран · Графит" width="180"> | <img src="docs/screenshots/1.0.0/04-home-qbix.png" alt="Главный экран · QBiX" width="180"> |

## Кастомизация

| Палитры | Фоны и иконки | Боковая панель |
|:---:|:---:|:---:|
| <img src="docs/screenshots/1.0.0/05-customization-palettes.png" alt="Кастомизация: палитры" width="230"> | <img src="docs/screenshots/1.0.0/06-customization-backgrounds-icons.png" alt="Кастомизация: фоны и иконки" width="230"> | <img src="docs/screenshots/1.0.0/14-sidebar.png" alt="Боковая панель QDone" width="230"> |

Палитры, иконки приложения, фоны, стартовая страница, личная фотография экрана запуска, анимации Кипера и виджета. Экскурсия «Знакомство с QDone» показывает настоящие элементы интерфейса.

## Календарь, фокус и KEEPER Lite

| Календарь | Фокус |
|:---:|:---:|
| <img src="docs/screenshots/1.0.0/07-calendar.png" alt="Календарь QDone" width="260"> | <img src="docs/screenshots/1.0.0/08-focus.png" alt="Экран фокуса QDone" width="260"> |

| Приветствие | Черновик задачи | Исправление |
|:---:|:---:|:---:|
| <img src="docs/screenshots/1.0.0/09-keeper-welcome.png" alt="KEEPER Lite: приветствие" width="210"> | <img src="docs/screenshots/1.0.0/10-keeper-draft.png" alt="KEEPER Lite: черновик задачи" width="210"> | <img src="docs/screenshots/1.0.0/11-keeper-correction.png" alt="KEEPER Lite: исправление черновика" width="210"> |

| Чат · Бирюза | Настройки помощника |
|:---:|:---:|
| <img src="docs/screenshots/1.0.0/12-keeper-turquoise.png" alt="Чат KEEPER Lite в бирюзовой теме" width="260"> | <img src="docs/screenshots/1.0.0/13-keeper-settings.png" alt="Настройки локального помощника QDone" width="260"> |

KEEPER Lite разбирает русский текст локально. Задача попадает в базу только после явного нажатия в проверенной карточке или обычной форме; текстовое «да» не сохраняет задачу. Подробнее: [KEEPER Lite](docs/KEEPER_LITE_RU.md) и [локальный помощник](docs/LOCAL_ASSISTANT_RU.md).

## Скачать и установить

Android 7.0+ (minSdk 24, targetSdk 36), пакет `com.qbix.qdone`. Google Play Services не требуются; поддерживаются Huawei/EMUI и другие оболочки.

| Файл | Назначение |
|---|---|
| [QDone-1.0.5-arm64-v8a.apk](https://github.com/VoKiLike/QDone-To-Do-List/releases/download/v1.0.5/QDone-1.0.5-arm64-v8a.apk) | ARM64 (`arm64-v8a`), versionCode 2068 — большинство современных телефонов |
| [QDone-1.0.5-universal.apk](https://github.com/VoKiLike/QDone-To-Do-List/releases/download/v1.0.5/QDone-1.0.5-universal.apk) | Universal (`armeabi-v7a`, `arm64-v8a`, `x86_64`), versionCode 68 |
| [SHA256SUMS.txt](https://github.com/VoKiLike/QDone-To-Do-List/releases/download/v1.0.5/SHA256SUMS.txt) | Контрольные суммы SHA-256 |

**Обновление.** QDone 1.0.5 устанавливается поверх QDone 1.0.4 (`com.qbix.qdone`) без удаления — задачи, настройки и установленная модель сохраняются. Для QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview автоматического обновления поверх старого ID нет: сохраните внешний JSON-экспорт из старого QDone, установите 1.0.5, импортируйте файл и только после проверки удаляйте старую установку. Подробнее: [переход на com.qbix.qdone](docs/ANDROID_QBIX_MIGRATION_RU.md); для 0.5.12 действуют [ограничения старого формата](docs/PHONE_0_5_12_TRANSFER_RU.md).

APK подписан production-ключом QDone 1.0.0. SHA-256 сертификата: `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.

## Архитектура и приватность

```mermaid
flowchart LR
    UI["Flutter / Dart · интерфейс и задачи"] --> DB["Drift / SQLite · локальная база"]
    UI --> SYS["Kotlin / Android"]
    SYS --> W["Виджет · уведомления · будильники"]
    SYS --> K["KEEPER Lite"]
    K --> R["ONNX Runtime в APK"]
    R --> P[".qkeeper · модель ставится отдельно"]
```

QDone не использует серверную базу или обязательную учётную запись. Задачи, настройки, история чатов и установленная модель остаются на телефоне. Внешние ссылки открываются только по явному нажатию в браузере; загрузка весов из приложения не выполняется. Подробнее: [архитектура](docs/ARCHITECTURE_RU.md).

## Сборка из исходников

Нужны Flutter 3.38.4, JDK 17, Android SDK 36 и NDK 28.2.13676358. Production-сборка требует локальный keystore и переменные `QDONE_RELEASE_*`; команды, подпись и проверка APK описаны в [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md).

| Каталог | Назначение |
|---|---|
| `lib/` | Flutter-приложение, задачи, настройки и KEEPER Lite |
| `android/` | Android-интеграция, виджет, уведомления и нативная часть KEEPER Lite |
| `test/` | Unit/widget-тесты |
| `docs/` | Архитектура, дизайн, релиз и скриншоты |
| `tooling/`, `tool/` | Сборка, проверки и брендинг |

## Документация

| Раздел | Содержание |
|---|---|
| [Архитектура](docs/ARCHITECTURE_RU.md) | Данные, Flutter/Kotlin, жизненный цикл и правила изменений |
| [Переход на com.qbix.qdone](docs/ANDROID_QBIX_MIGRATION_RU.md) | Новый Android ID, внешний экспорт/импорт JSON и перенос данных |
| [Сборка и выпуск](docs/BUILD_RELEASE_RU.md) | Production-подпись, сертификат и проверка APK |
| [KEEPER Lite](docs/KEEPER_LITE_RU.md) | Формат `.qkeeper`, установка, замена и откат модели |
| [Контракт черновика](docs/KEEPER_TASK_DRAFT_P1_RU.md) · [Извлечение полей](docs/KEEPER_SOURCE_FIELDS_RU.md) | Напоминания, повторы, длинные диктовки и правила разбора |
| [Календарные запросы](docs/KEEPER_TASK_QUERIES_RU.md) · [Группа задач](docs/KEEPER_BATCH_RU.md) · [Сохранённые задачи](docs/KEEPER_SAVED_ACTIONS_RU.md) | Запросы к расписанию, отдельные карточки для 2–5 задач, поиск и подтверждение действий с уже сохранённой задачей |
| [Локальный помощник](docs/LOCAL_ASSISTANT_RU.md) | Быстрая запись и черновики задач |
| [Дизайн-система](docs/DESIGN_SYSTEM_RU.md) | Интерфейс, шрифты и лицензии активов |
| [История версий](CHANGELOG.md) | Изменения по релизам |
| [Индекс документации](docs/README.md) | Все разделы проекта |

## Команда и лицензия

QDone развивает **QBiX Team** · [qbixteam.ru](https://qbixteam.ru/). © 2026 volkoweb studio / QBiX Team. Прикладной код распространяется под **GPL-3.0-only** ([LICENSE](LICENSE.md)); исходный код доступен в этом репозитории. Поставляемые шрифты и заимствованные иконки имеют собственные лицензии, перечисленные в [дизайн-системе](docs/DESIGN_SYSTEM_RU.md) и [лицензии Material Icons](docs/material-icons/LICENSE). Веса KEEPER Lite и приватные ключи в репозиторий и APK не входят.

<div align="center">

**QDone · QBiX Team**
[Скачать](https://github.com/VoKiLike/QDone-To-Do-List/releases) · [Документация](docs/README.md) · [Сайт QBiX](https://qbixteam.ru/)

</div>
