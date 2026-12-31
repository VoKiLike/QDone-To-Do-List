<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="QDone" width="104">

# QDone v1.0.8 · QBiX Team

**Офлайн-планировщик задач для Android**

Задачи, подзадачи, календарь, напоминания, Android-виджеты, локальный помощник KEEPER Lite и офлайн-диктовка QBiX Voice Spectrum — без сети и сервисов Google.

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

## Что нового в 1.0.8

- **Русская разговорная речь:** компактный офлайн-словарь 138 659 повелительных форм помогает перепроверять намерение новой задачи при явной разговорной команде. Заголовок остаётся исходным. [Происхождение и лицензия словаря CC BY-SA 4.0](assets/linguistics/NOTICE.md).
- **Разбор задач:** явное напоминание с конкретным временем корректнее отделяется от поправки предварительного интервала; добавлены отдельные разговорные команды начала новой записи (например, «закинь таску»). Повторное сохранение одной карточки не создаёт дубликат.
- **Установка KEEPER Lite:** загрузка подписанного пакета из официального репозитория Hugging Face или по допустимой ссылке на файл HF по явной команде пользователя; ручная установка из файла сохранена. Для официальной кнопки требуется публичный файл `Keeper-Lite.qkeeper` в корне `QBiXTeam/keeper-lite`; [инструкция](docs/KEEPER_LITE_RU.md). Совместимый подписанный пакет `Keeper-Lite-0.21.qkeeper` устанавливается отдельно из файла или по явной загрузке из Hugging Face и в APK не входит.

## Что нового в 1.0.7

- **KEEPER Lite:** точное единое название с двумя связанными действиями при одном подтверждённом сроке и времени. Один дополнительный разбор отдельных ясных новых записей без действующего черновика и только при подтверждённых исходных полях. Никакого сохранения без штатной карточки.
- **QBiX Voice Spectrum:** чётче откликается на тихую речь; осциллограмма использует ограниченное усиление визуализации реального сигнала. В тишине лишние кадры не запускаются. PCM, микрофон и ASR не меняются.
- **Ручные обновления:** «О приложении» открывает страницу последнего выпуска QDone на GitHub, настройки помощника — официальный репозиторий KEEPER Lite на Hugging Face. Загрузка и установка остаются ручными, каждый пакет модели проходит существующую проверку подписи. Формат `.qkeeper` сохранён; подписанная 0.20 ставится отдельно.

## Голосовой ввод (с 1.0.6)

- **Офлайн-диктовка QBiX Voice Spectrum:** локальная русская диктовка в чате локального помощника на совместимых ARM64-устройствах. TinyASR — разработка Telegram, интегрированная командой QBiX; вместе с Silero VAD она работает без интернета. На остальных ABI сохраняется обычный текстовый ввод.
- **Живой текст и спектр:** предварительный и окончательный текст можно редактировать и копировать до отправки. QBiX Voice Spectrum рисует шесть мягких вращающихся лепестков и осциллограмму по реальным PCM-данным без фиксированной сетки.
- **Виджет и приватное окно:** виджет QDone Voice изменяемого размера, микрофоны в шапке «План»/«Фокус», общая палитра и прозрачность. Центрированное окно диктовки позволяет проверить текст, скопировать его или нажать «В Кипер» — текст откроется в обычном чате для штатного распознавания. Задача сохраняется только после подтверждения карточки.
- **Безопасность и совместимость:** нет фоновой записи и разрешения `SYSTEM_ALERT_WINDOW`; приложение подключается к сети только по явной команде загрузки модели. KEEPER Lite 0.19/0.20/0.21, формат `.qkeeper`, подпись и веса не менялись; установленная модель сохраняется. `com.qbix.qdone` и production-подпись прежние; QDone 1.0.7 устанавливается поверх 1.0.6 без удаления.

## QDone в действии

https://github.com/user-attachments/assets/68295565-d8d7-44eb-81b2-92ee3e3591e5

Видео-демонстрация также доступна в репозитории: [QDone-Showcase.mp4](docs/media/QDone-Showcase.mp4).

## QBiX Voice Spectrum

| Indigo | Turquoise |
|:---:|:---:|
| <img src="docs/screenshots/1.0.6/03-recording-indigo.png" alt="QBiX Voice Spectrum · Indigo" width="240"> | <img src="docs/screenshots/1.0.6/07-recording-turquoise-1.0x.png" alt="QBiX Voice Spectrum · Turquoise" width="240"> |

| Light · 1.0x | Dark · 1.5x |
|:---:|:---:|
| <img src="docs/screenshots/1.0.6/07-recording-light-1.0x.png" alt="QBiX Voice Spectrum · Light" width="240"> | <img src="docs/screenshots/1.0.6/07-recording-dark-1.5x.png" alt="QBiX Voice Spectrum · Dark 1.5x" width="240"> |

Голосовой ввод полностью локальный: звук обрабатывается на устройстве, звуковая дорожка не сохраняется и не отправляется. Подробнее: [QBiX Voice Spectrum](docs/VOICE_SPECTRUM_RU.md).

## Возможности

| Возможность | Что делает QDone |
|---|---|
| Задачи | Срок, время, категория, приоритет, повторения, архив, выполнение и отмена, история выполнения. Просрочка считается по местному календарному дню. |
| Подзадачи | До 15 пунктов с собственными отметками. Отметка подзадачи не завершает родительскую задачу. |
| Календарь | Месячная сетка с маркерами задач, повторений и выполненных дел. |
| Напоминания | Локальные системные уведомления, включая второй сигнал. Показ уведомлений и точные будильники настраиваются отдельно. |
| Android-виджет | «План» и «Фокус», прокрутка по строкам, палитра и прозрачность, до 100 задач и действия прямо с рабочего стола. Отдельный изменяемый виджет QDone Voice и микрофоны в шапке открывают приватное окно диктовки. |
| QBiX Voice Spectrum | Локальная русская диктовка на совместимых ARM64-устройствах: TinyASR (разработка Telegram, интегрирована командой QBiX) и Silero VAD без интернета; живой текст, копирование и редактирование, спектр из шести мягких лепестков и реальной PCM-осциллограммы, передача «В Кипер» в штатный чат. На остальных ABI — текстовый ввод. |
| Оформление | Современный и классический интерфейсы на одной базе; палитры Индиго, Бирюза, Графит, QBiX и системная; «Волна», «Линия», «Клавиши», «Стекло» и боковая панель; фоны «Сетка», «Сияние», «Течения», «Переплетение». |
| KEEPER Lite | Офлайн-разбор русской фразы в черновик задачи, запросы к расписанию, группы из 2–5 задач и отдельное подтверждение действий над сохранёнными задачами. ONNX Runtime входит в APK, веса устанавливаются отдельно из подписанного `.qkeeper`: стабильный комплект 0.16, закреплённые 0.9/0.11 и подписанные QBiX 0.19/0.20/0.21. |
| Приватность | Данные и звук обрабатываются на телефоне; release-APK не запрашивает `SYSTEM_ALERT_WINDOW`, не ведёт фоновую запись; `INTERNET` используется только для явной загрузки модели; распознавание и хранение не используют сеть и работает без сервисов Google. |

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

Файлы выпуска 1.0.8 доступны в [GitHub Releases](https://github.com/VoKiLike/QDone-To-Do-List/releases/tag/v1.0.8).

Android 7.0+ (minSdk 24, targetSdk 36), пакет `com.qbix.qdone`. Google Play Services не требуются; поддерживаются Huawei/EMUI и другие оболочки.

| Файл | Назначение |
|---|---|
| `QDone-1.0.8-arm64-v8a.apk` | ARM64 (`arm64-v8a`), versionCode 2071 — большинство современных телефонов; офлайн-диктовка QBiX Voice Spectrum |
| `QDone-1.0.8-universal.apk` | Universal (`armeabi-v7a`, `arm64-v8a`, `x86_64`), versionCode 71; диктовка доступна на ARM64-устройствах |
| `SHA256SUMS.txt` | Контрольные суммы SHA-256 |

**Обновление.** QDone 1.0.8 устанавливается поверх QDone 1.0.7 (`com.qbix.qdone`) без удаления — задачи, настройки и установленная модель сохраняются. Лучше сохранять тип APK: ARM64 split имеет больший код версии, чем Universal. Для QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview автоматического обновления поверх старого ID нет: сохраните внешний JSON-экспорт из старого QDone, установите 1.0.8, импортируйте файл и только после проверки удаляйте старую установку. Подробнее: [переход на com.qbix.qdone](docs/ANDROID_QBIX_MIGRATION_RU.md); для 0.5.12 действуют [ограничения старого формата](docs/PHONE_0_5_12_TRANSFER_RU.md).

Для обновления APK должен быть подписан прежним production-ключом QDone 1.0.0. SHA-256 сертификата: `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.

## Архитектура и приватность

```mermaid
flowchart LR
    UI["Flutter / Dart · интерфейс и задачи"] --> DB["Drift / SQLite · локальная база"]
    UI --> SYS["Kotlin / Android"]
    UI --> SYS
    SYS --> W["Виджет · уведомления · будильники"]
    SYS --> K["KEEPER Lite"]
    K --> R["ONNX Runtime в APK"]
    R --> P[".qkeeper · модель ставится отдельно"]
    MIC["Микрофон · только по явному нажатию"] --> V["QBiX Voice Spectrum · TinyASR + Silero VAD (ARM64, офлайн)"]
    V --> UI
```

QDone не использует серверную базу или обязательную учётную запись. QDone обрабатывает данные и звук локально, не передаёт их на серверы QBiX или Telegram. Системные резервные копии Android и буфер обмена зависят от настроек ОС; копирование и внешний экспорт выполняются явно. Голосовой ввод обрабатывает PCM локально, не ведёт фоновую запись и не сохраняет звуковую дорожку; внешние ссылки открываются только по явному нажатию в браузере. Сеть используется только по явной команде пользователя для загрузки подписанного пакета KEEPER Lite по HTTPS из официального источника Hugging Face; распознавание, хранение задач и голосовой ввод остаются офлайн. Подробнее: [архитектура](docs/ARCHITECTURE_RU.md).

## Сборка из исходников

Нужны Flutter 3.38.4, JDK 17, Android SDK 36, NDK 28.2.13676358, CMake 3.22.1, Gradle 8.14, Rust 1.101.0 (edition 2024) с target `aarch64-linux-android` и `cargo`/`rustc` в PATH. Перед сборкой проверьте встроенные ASR/VAD ресурсы: `python tooling/voice_asr/verify_vendor.py` (Python 3.11+). Production-сборка требует локальный keystore и переменные `QDONE_RELEASE_*`; команды, подпись и проверка APK описаны в [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md).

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
| [QBiX Voice Spectrum](docs/VOICE_SPECTRUM_RU.md) | Офлайн-диктовка TinyASR/Silero VAD, спектр, виджет QDone Voice и границы приватности |
| [KEEPER Lite](docs/KEEPER_LITE_RU.md) | Формат `.qkeeper`, установка, замена и откат модели |
| [Контракт черновика](docs/KEEPER_TASK_DRAFT_P1_RU.md) · [Извлечение полей](docs/KEEPER_SOURCE_FIELDS_RU.md) | Напоминания, повторы, длинные диктовки и правила разбора |
| [Календарные запросы](docs/KEEPER_TASK_QUERIES_RU.md) · [Группа задач](docs/KEEPER_BATCH_RU.md) · [Сохранённые задачи](docs/KEEPER_SAVED_ACTIONS_RU.md) | Запросы к расписанию, отдельные карточки для 2–5 задач, поиск и подтверждение действий с уже сохранённой задачей |
| [Локальный помощник](docs/LOCAL_ASSISTANT_RU.md) | Быстрая запись и черновики задач |
| [Дизайн-система](docs/DESIGN_SYSTEM_RU.md) | Интерфейс, шрифты и лицензии активов |
| [История версий](CHANGELOG.md) | Изменения по релизам |
| [Индекс документации](docs/README.md) | Все разделы проекта |

## Команда и лицензия

QDone развивает **QBiX Team** · [qbixteam.ru](https://qbixteam.ru/). © 2026 volkoweb studio / QBiX Team. Прикладной код распространяется под **GPL-3.0-only** ([LICENSE](LICENSE.md)); исходный код доступен в этом репозитории. Поставляемые шрифты и заимствованные иконки имеют собственные лицензии, перечисленные в [дизайн-системе](docs/DESIGN_SYSTEM_RU.md) и [лицензии Material Icons](docs/material-icons/LICENSE).

Голосовой ввод использует открытые ресурсы TinyASR (runtime — dkaraush; модель — Telegram Messenger) под **Apache-2.0** и Silero VAD под **MIT**. Разработка Telegram TinyASR интегрирована командой QBiX. Уведомления и тексты лицензий включены в APK: [NOTICE](android/app/src/main/assets/voice_asr/NOTICE.txt), [TinyASR License](android/app/src/main/assets/voice_asr/TinyASR-LICENSE.txt), [Silero VAD License](android/app/src/main/assets/voice_asr/Silero-VAD-LICENSE.txt). Данные офлайн-словаря повелительных форм распространяются отдельно под **CC BY-SA 4.0**; происхождение и полный текст — [NOTICE](assets/linguistics/NOTICE.md) и [CC-BY-SA-4.0](assets/linguistics/CC-BY-SA-4.0.txt). Веса KEEPER Lite, подписанные `.qkeeper` и приватные ключи в репозиторий и APK не входят.

<div align="center">

**QDone · QBiX Team**
[Скачать](https://github.com/VoKiLike/QDone-To-Do-List/releases) · [Документация](docs/README.md) · [Сайт QBiX](https://qbixteam.ru/)

</div>
