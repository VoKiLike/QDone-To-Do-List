# Сборка и выпуск QDone 1.0.5

Документ описывает production-сборку Android-релиза 1.0.5+68 с постоянным ID `com.qbix.qdone`. Перенос со старых ID и внешний JSON — [ANDROID_QBIX_MIGRATION_RU.md](ANDROID_QBIX_MIGRATION_RU.md). Для новых версий используются универсальные скрипты `tooling/build_release.ps1` и `docs/android-qa/verify-release.ps1`; скрипты `1.0.2` оставлены для исторической сборки старого ID.

## Требования к сборочной среде

- Windows PowerShell 5.1+ (скрипты `tooling/*.ps1` и `docs/android-qa/*.ps1`), Python 3 для `docs/android-qa/inspect-apk.py`.
- Flutter `3.38.4` / Dart `3.10.3` (ограничение SDK задано в `pubspec.yaml`).
- JDK 17 (`JAVA_HOME`).
- Android SDK Platform 36, Build-Tools 36.0.0 с `apksigner.bat`, NDK `28.2.13676358`; переменная `ANDROID_SDK_ROOT` или `ANDROID_HOME`.
- Сеть нужна только для первичной загрузки зависимостей Gradle/pub; приложение и release-APK работают офлайн.

## Голосовой ввод (ветка разработки, не релиз 1.0.5)

- Для нативной ARM64-сборки дополнительно нужны CMake 3.22.1, Rust с поддержкой edition 2024, Cargo в PATH и `rustup target add aarch64-linux-android`. CMake использует закреплённый Rust runtime локально, `--offline --locked` и NDK 28.2.13676358.
- Проверить `python tooling/voice_asr/verify_vendor.py` перед сборкой: только два публичных ресурса TinyASR / Silero входят в APK (`voice_asr/`, суммарный размер gzip 35 337 796 байт). Приватные файлы или веса KEEPER по-прежнему запрещены. [Происхождение и хеши](../tooling/voice_asr/README.md).
- Первый ARM64 Preview предназначен для параллельной установки и использует отдельный ID и отладочную подпись. Это не production APK; не удалять установленный QDone и не подменять сертификат. У пользователя отдельная установленная модель KEEPER.
- Проверки APK включают ARM64 ELF и выравнивание сегментов 16 КиБ, встроенные gzip, наличие `RECORD_AUDIO`, отсутствие `INTERNET`. Наличие микрофона не является обязательным условием установки. Для прочих ABI сохраняется обычный текстовый ввод.

## Идентичность релиза

| Параметр | Значение |
|---|---|
| applicationId | `com.qbix.qdone` |
| namespace | `com.volkoweb.qdone` (внутренний namespace и имена Android-компонентов сохранены) |
| Название приложения | `QDone` |
| Версия | `1.0.5` (`versionName`), pubspec `1.0.5+68` |
| versionCode | Universal `68`; ARM64 split `2068` (`68 + 2000`, Flutter 3.38.4) |
| minSdk / targetSdk | 24 / 36 |
| KEEPER Lite | включён (`qdoneKeeperLite=true`); ONNX Runtime `1.22.0`; подписанная QBiX модель 0.19 устанавливается отдельно через `.qkeeper`; стабильный комплект 0.16 и контракт не менялись; веса в APK отсутствуют |
| Release-манифест | `INTERNET` удалён; label `QDone` без слова Preview |
| Production-сертификат SHA-256 | `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (тот же ключ 1.0.0) |

Production-ключ хранится **вне Git** и задаётся только локальными переменными окружения:

```
QDONE_RELEASE_KEYSTORE
QDONE_RELEASE_STORE_PASSWORD
QDONE_RELEASE_KEY_ALIAS
QDONE_RELEASE_KEY_PASSWORD
```

Для автоматической сверки отпечатка можно также задать `QDONE_RELEASE_CERT_SHA256`. Не коммитьте keystore, пароли, `.properties` с секретами и резервные копии ключа. На сборочной машине владельца файл ключа и локальный `release-signing.env.ps1` лежат в папке `C:\Users\Кирилл\.qdone-release\` (вне репозитория); для переноса на другой компьютер создайте резервную копию ключа и пароля в защищённом месте.

Ключ 1.0.0 — production-ключ (RSA 4096, `SHA256withRSA`, срок 10 000 дней), которым подписан и 1.0.5. Он не совпадает с сертификатами QDone 0.5.x и Preview-сборок. ID `com.qbix.qdone` устанавливается отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview: автоматического обновления поверх старого ID нет, перенос данных — внешним экспортом/импортом JSON по [инструкции](ANDROID_QBIX_MIGRATION_RU.md). Внутри нового ID `com.qbix.qdone` последующие версии, включая 1.0.5, обновляются поверх с тем же ключом и сохраняют данные.

## Команда сборки

PowerShell из корня релизного checkout:

```powershell
. "C:\Users\Кирилл\.qdone-release\release-signing.env.ps1"
.\tooling\build_release.ps1
```

Скрипт `tooling/build_release.ps1`:

1. Читает `MAJOR.MINOR.PATCH+CODE` из `pubspec.yaml` (`1.0.5+68`).
2. Требует все четыре переменные `QDONE_RELEASE_*` и существующий keystore.
3. Выставляет `ORG_GRADLE_PROJECT_qdoneKeeperLite=true` и `ORG_GRADLE_PROJECT_qdoneProductionRelease=true`, удаляет Preview-флаги.
4. Выполняет `flutter pub get --enforce-lockfile`, `flutter analyze`, `flutter test`.
5. Передаёт Gradle явные свойства `--android-project-arg=qdoneKeeperLite=true` и `--android-project-arg=qdoneProductionRelease=true`.
6. Собирает Universal (`android-arm,android-arm64,android-x64`) с `--build-name=1.0.5 --build-number=68` и ARM64 split (`--split-per-abi --target-platform=android-arm64`).
7. Копирует APK в `dist/qdone-1.0.5/` под именами `QDone-1.0.5-universal.apk` и `QDone-1.0.5-arm64-v8a.apk`.
8. Запускает `docs/android-qa/verify-release.ps1` и сохраняет `SHA256SUMS.txt`.

Gradle-конфигурация в `android/app/build.gradle.kts` при `qdoneProductionRelease=true` требует production-подпись, KEEPER Lite и запрещает Preview-флаги. Без этих переменных локальная debug-сборка может использовать debug-подпись; она не предназначена для распространения.

## Проверка APK

Отдельно, без установки на устройство:

```powershell
.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.5 `
  -Version 1.0.5 -BaseCode 68 `
  -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631
```

Скрипт проверяет:

- `apksigner verify --verbose --print-certs` и совпадение сертификата обоих APK с ожидаемым отпечатком;
- `applicationId=com.qbix.qdone`, `versionName=1.0.5`, `versionCode` `68`/`2068`;
- метку приложения и launcher-alias `QDone` (без `Preview`), внутренние компоненты namespace `com.volkoweb.qdone`;
- `minSdk=24`, `targetSdk=36`, `debuggable=false`;
- отсутствие `android.permission.INTERNET` в release-манифесте;
- наличие ABI и нативных библиотек, включая `libonnxruntime.so` и `libonnxruntime4j_jni.so`, для каждого заявленного ABI;
- отсутствие в APK файлов `.onnx`, `.qkeeper`, `contract.json`, `tokenizer.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`.

Ручная диагностика метаданных: `python docs/android-qa/inspect-apk.py <apk>` (скрипт читает бинарный манифест и ELF-заголовки, но не заменяет `apksigner`). Выравнивание проверяется отдельно для каждого APK: `zipalign -c -v 4 QDone-1.0.5-*.apk` (команда должна завершиться успешно).

## Артефакты выпуска 1.0.5 (28.12.2026)

- `QDone-1.0.5-universal.apk`: 123 579 302 байта, код `68`, SHA-256 `c1ecb0791ffeae67446af466bc1f65b169b0b4e21e26191665eff053c7b82692`.
- `QDone-1.0.5-arm64-v8a.apk`: 44 006 157 байт, код `2068`, SHA-256 `ecdbd27558f4a66acd49ccded5fdbe3228a121941da0495b59fe8e572db1ff18`.
- Итоги — в `dist/qdone-1.0.5/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.5`, коды `68`/`2068`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех ABI Universal и в ARM64; `INTERNET` отсутствует; веса, `.qkeeper` и ключи не включены; `zipalign -c -v 4` — успешно.

## Артефакты выпуска 1.0.4 (28.12.2026, история)

- `QDone-1.0.4-universal.apk`: 123 562 918 байт, код `67`, SHA-256 `7221f7e928b2d6de24022b31b4d08d19155d510a83fd2b03a23a269561444c4a`.
- `QDone-1.0.4-arm64-v8a.apk`: 44 006 157 байт, код `2067`, SHA-256 `ca6e1c5ce9b30d66b1c9c0443c5d05e723552785c6642cdcc5bc895c58b0f312`.
- Итоги — в `dist/qdone-1.0.4/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.4`, коды `67`/`2067`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех ABI Universal и в ARM64; `INTERNET` отсутствует; веса, `.qkeeper` и ключи не включены; `zipalign -c -v 4` — успешно.

## Артефакты выпуска 1.0.3 (27.12.2026, история)

- `QDone-1.0.3-universal.apk`: 123 366 138 байт, код `66`, SHA-256 `4a244d5f2c414c43254a7c32212937782871e1e96a66f85244c1b9d682bb4777`.
- `QDone-1.0.3-arm64-v8a.apk`: 43 940 453 байта, код `2066`, SHA-256 `79ad15cf6ac1a0ae748ad3d908c48b14305144bb4feb74d3222313027fe65b21`.
- Итоги — в `dist/qdone-1.0.3/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.3`, коды `66`/`2066`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех ABI Universal и в ARM64; `INTERNET` отсутствует; веса, `.qkeeper` и ключи не включены.

## Артефакты и Git

- Папка `dist/` не коммитится; готовые APK, `SHA256SUMS.txt` и документация выпуска прикладываются к GitHub Release отдельно.
- Релиз 1.0.5 выпускается из `main` обычным push без переписывания истории; тег `v1.0.5` — аннотированный. Релизы 1.0.0–1.0.4 и их теги сохраняются.
- Preview-ветка `preview/qdone-0.6` остаётся отдельной ветвью разработки с пакетом `com.volkoweb.qdone.preview.v3`.
