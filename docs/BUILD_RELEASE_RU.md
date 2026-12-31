# Сборка и выпуск QDone 1.0.8

Документ описывает production-сборку Android-релиза 1.0.8+71 с постоянным ID `com.qbix.qdone`. Перенос со старых ID и внешний JSON — [ANDROID_QBIX_MIGRATION_RU.md](ANDROID_QBIX_MIGRATION_RU.md). Для новых версий используются универсальные скрипты `tooling/build_release.ps1` и `docs/android-qa/verify-release.ps1`; скрипты `1.0.2` оставлены для исторической сборки старого ID.

## Требования к сборочной среде

- Windows PowerShell 5.1+ (скрипты `tooling/*.ps1` и `docs/android-qa/*.ps1`), Python 3.11+ для `docs/android-qa/inspect-apk.py` и `tooling/voice_asr/verify_vendor.py`.
- Flutter `3.38.4` / Dart `3.10.3` (ограничение SDK задано в `pubspec.yaml`).
- JDK 17 (`JAVA_HOME`), Gradle `8.14` (wrapper).
- Android SDK Platform 36, Build-Tools 36.0.0 с `apksigner.bat` и `zipalign.exe`, NDK `28.2.13676358`, CMake `3.22.1`; переменная `ANDROID_SDK_ROOT` или `ANDROID_HOME`.
- Rust stable `1.101.0` (edition 2024), `cargo` и `rustc` в `PATH` при вызове CMake; выполнено `rustup target add aarch64-linux-android`.
- Сеть нужна для первичной загрузки зависимостей Gradle/pub и опциональной загрузки модели по явной команде пользователя; задачи, диктовка, распознавание и модель работают офлайн.

## Голосовой ввод QBiX Voice Spectrum (с 1.0.6)

- Для нативной ARM64-сборки нужны Rust stable `1.101.0` с поддержкой edition 2024, CMake `3.22.1`, NDK `28.2.13676358`, `cargo` и `rustc` в `PATH` и target `aarch64-linux-android`. CMake собирает закреплённый TinyASR локально с `--offline --locked`; на остальных ABI обычный текстовый ввод, ASR не запускается.
- Перед сборкой проверить ресурсы: `python tooling/voice_asr/verify_vendor.py`. Только два публичных ресурса TinyASR / Silero входят в APK (`voice_asr/`, суммарный размер gzip 35 337 796 байт): TinyASR — Apache-2.0 (runtime dkaraush, модель Telegram Messenger, интегрирована командой QBiX), Silero VAD — MIT. Приватные файлы или веса KEEPER по-прежнему запрещены. [Происхождение и хеши](../tooling/voice_asr/README.md).
- Production ARM64 содержит `libqdone_voice.so` и встроенные gzip ASR-ресурсы; Universal содержит те же ресурсы и поддерживает диктовку на ARM64-устройствах. Production ARM64 versionCode = base + 2000, он выше Universal versionCode.
- Проверки APK включают ARM64 ELF (включая 16 КБ-совместимость), `libsqlite3.so`, `libqdone_voice.so`, встроенные `.qgz` TinyASR/Silero и лицензии, `RECORD_AUDIO`, наличие `INTERNET` исключительно для явной загрузки модели и отсутствие `SYSTEM_ALERT_WINDOW`, `zipalign -c -v 4` и `zipalign -c -P 16 -v 4`. Наличие микрофона не является обязательным условием установки. Для прочих ABI сохраняется обычный текстовый ввод.

## Идентичность релиза

| Параметр | Значение |
|---|---|
| applicationId | `com.qbix.qdone` |
| namespace | `com.volkoweb.qdone` (внутренний namespace и имена Android-компонентов сохранены) |
| Название приложения | `QDone` |
| Версия | `1.0.8` (`versionName`), pubspec `1.0.8+71` |
| versionCode | Universal `71`; ARM64 split `2071` (`71 + 2000`, Flutter 3.38.4) |
| minSdk / targetSdk | 24 / 36 |
| KEEPER Lite | включён (`qdoneKeeperLite=true`); ONNX Runtime `1.22.0`; совместимые подписанные QBiX пакеты 0.19/0.20/0.21 устанавливаются отдельно через `.qkeeper`; формат, подпись, trust anchor, стабильный комплект 0.16 и веса не меняются |
| Голосовой ввод | TinyASR (Rust/JNI) + Silero VAD только на `arm64-v8a`; встроенные публичные gzip-ресурсы, `RECORD_AUDIO`; на остальных ABI текстовый ввод |
| Release-манифест | `INTERNET` для явной загрузки модели; `SYSTEM_ALERT_WINDOW` и `REQUEST_INSTALL_PACKAGES` отсутствуют; `RECORD_AUDIO` присутствует; label `QDone` без слова Preview |
| Production-сертификат SHA-256 | `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (тот же ключ 1.0.0) |

Production-ключ хранится **вне Git** и задаётся только локальными переменными окружения:

```
QDONE_RELEASE_KEYSTORE
QDONE_RELEASE_STORE_PASSWORD
QDONE_RELEASE_KEY_ALIAS
QDONE_RELEASE_KEY_PASSWORD
```

Для автоматической сверки отпечатка можно также задать `QDONE_RELEASE_CERT_SHA256`. Не коммитьте keystore, пароли, `.properties` с секретами и резервные копии ключа. На сборочной машине владельца файл ключа и локальный `release-signing.env.ps1` лежат в папке `C:\Users\Кирилл\.qdone-release\` (вне репозитория); для переноса на другой компьютер создайте резервную копию ключа и пароля в защищённом месте.

Ключ 1.0.0 — production-ключ (RSA 4096, `SHA256withRSA`, срок 10 000 дней), которым подписаны 1.0.6, 1.0.7 и 1.0.8. Он не совпадает с сертификатами QDone 0.5.x и Preview-сборок. ID `com.qbix.qdone` устанавливается отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview: автоматического обновления поверх старого ID нет, перенос данных — внешним экспортом/импортом JSON по [инструкции](ANDROID_QBIX_MIGRATION_RU.md). Внутри нового ID `com.qbix.qdone` последующие версии, включая 1.0.8, обновляются поверх с тем же ключом и сохраняют данные и установленную модель.

## Команда сборки

PowerShell из корня релизного checkout:

```powershell
$env:PATH = "C:\Users\Кирилл\.cargo\bin;C:\dev\android-sdk\cmake\3.22.1\bin;$env:PATH"
. "C:\Users\Кирилл\.qdone-release\release-signing.env.ps1"
python tooling\voice_asr\verify_vendor.py
.\tooling\build_release.ps1
```

Скрипт `tooling/build_release.ps1`:

1. Читает `MAJOR.MINOR.PATCH+CODE` из `pubspec.yaml` (`1.0.8+71`).
2. Требует все четыре переменные `QDONE_RELEASE_*` и существующий keystore.
3. Выставляет `ORG_GRADLE_PROJECT_qdoneKeeperLite=true` и `ORG_GRADLE_PROJECT_qdoneProductionRelease=true`, удаляет Preview-флаги.
4. Выполняет `flutter pub get --enforce-lockfile`, `flutter analyze`, `flutter test`.
5. Передаёт Gradle явные свойства `--android-project-arg=qdoneKeeperLite=true` и `--android-project-arg=qdoneProductionRelease=true`.
6. Собирает Universal (`android-arm,android-arm64,android-x64`) с `--build-name=1.0.8 --build-number=71`, копирует готовый Universal APK в `dist/qdone-1.0.8/QDone-1.0.8-universal.apk`, затем собирает ARM64 split (`--split-per-abi --target-platform=android-arm64`) и копирует `QDone-1.0.8-arm64-v8a.apk`.
   Перед каждой из двух сборок скрипт очищает `.dart_tool/flutter_build` и `build/native_assets`: иначе Flutter 3.38 может счесть `install_code_assets` выполненным по старому stamp и не скопировать `libsqlite3.so` для очередной цели. Готовый Universal APK к этому моменту уже сохранён в `dist/`.
8. Запускает `docs/android-qa/verify-release.ps1` и сохраняет `SHA256SUMS.txt`.

Gradle-конфигурация в `android/app/build.gradle.kts` при `qdoneProductionRelease=true` требует production-подпись, KEEPER Lite и запрещает Preview-флаги. Без этих переменных локальная debug-сборка может использовать debug-подпись; она не предназначена для распространения.

## Проверка APK

Отдельно, без установки на устройство:

```powershell
.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.8 `
  -Version 1.0.8 -BaseCode 71 `
  -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631
```

Скрипт проверяет:

- `apksigner verify --verbose --print-certs` и совпадение сертификата обоих APK с ожидаемым отпечатком;
- `applicationId=com.qbix.qdone`, `versionName=1.0.8`, `versionCode` `71`/`2071`; ARM64 versionCode выше Universal;
- метку приложения и launcher-alias `QDone` (без `Preview`), внутренние компоненты namespace `com.volkoweb.qdone`;
- `minSdk=24`, `targetSdk=36`, `debuggable=false`;
- наличие `android.permission.INTERNET` и отсутствие `android.permission.SYSTEM_ALERT_WINDOW` / `android.permission.REQUEST_INSTALL_PACKAGES`, наличие `android.permission.RECORD_AUDIO` в release-манифесте;
- наличие ABI и нативных библиотек, включая `libsqlite3.so`, `libonnxruntime.so`, `libonnxruntime4j_jni.so` для каждого заявленного ABI и `libqdone_voice.so` на `arm64-v8a`;
- встроенные `voice_asr/en-ru-uk.tzf.qgz`, `voice_asr/silero_vad.onnx.qgz`, `manifest.json` и лицензионные уведомления в APK; содержимое `.qgz` совпадает с закреплёнными gzip-ресурсами;
- отсутствие в APK файлов `.onnx`/`.qkeeper` вне разрешённых `.qgz`, а также `contract.json`, `tokenizer.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`; посторонние `.qgz` запрещены;
- `apksigner` и `zipalign -c -v 4` для обоих APK.

Ручная диагностика метаданных: `python docs/android-qa/inspect-apk.py <apk>` (скрипт читает бинарный манифест и ELF-заголовки, но не заменяет `apksigner`). Выравнивание проверяется для каждого APK: `zipalign -c -v 4 QDone-1.0.8-*.apk` и для 16 КБ-страниц `zipalign -c -P 16 -v 4 QDone-1.0.8-*.apk` (обе команды должны завершиться успешно).

## Артефакты выпуска 1.0.8 (31.12.2026)

- `QDone-1.0.8-universal.apk`: 160 965 962 байта, код `71`, SHA-256 `d869fa1c0d7f9ee410376861c82a908a521fd1dd9a649ec75190fb9fafb0c640`.
- `QDone-1.0.8-arm64-v8a.apk`: 80 835 608 байт, код `2071`, SHA-256 `68f8201a4df7e16558dadbfd98d48280447c0954880bcb0ce2b7e21637370dac`.
- Итоги — в `dist/qdone-1.0.8/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.8`, коды `71`/`2071`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `minSdk 24`, `targetSdk 36`, `debuggable=false`; `RECORD_AUDIO` и `INTERNET` присутствуют, `SYSTEM_ALERT_WINDOW` и `REQUEST_INSTALL_PACKAGES` отсутствуют, `usesCleartextTraffic=false`; `libsqlite3.so`, `libonnxruntime.so`, `libonnxruntime4j_jni.so` во всех заявленных ABI и `libqdone_voice.so` на `arm64-v8a`, всего 8 нативных `.so` на ARM64; встроенные `voice_asr/en-ru-uk.tzf.qgz`, `voice_asr/silero_vad.onnx.qgz`, `manifest.json`, лицензии и уведомления, а также `assets/linguistics/ru_imperatives.qvi` (SHA-256 `cbb56dd93e5c97b0bde70fbb2475d0dff2dd9d46a06010d2313a9f731037c5ab`), `NOTICE.md` и `CC-BY-SA-4.0.txt` присутствуют; `.qgz` хранятся без сжатия и совпадают по SHA-256 с закреплёнными gzip-ресурсами; сырых весов, `.qkeeper`, ключей и старых `.gz`/`.onnx`/`.tzf` нет; ZIP-целостность подтверждена; ARM64 ELF `PT_LOAD` выровнены на 16 КБ (`0x4000`/`0x10000`); `apksigner verify` (v2) и `zipalign -c -v 4`/`zipalign -c -P 16 -v 4` — успешно. Подписанный `Keeper-Lite-0.21.qkeeper` (SHA-256 `6e495aad9648fa31e9b0689dfb63fef03b5eb1aed14ea3a7ce554b8c5f6228bc`) не переподписывался, его веса не менялись и в APK/репозиторий не входят; физическое устройство и веса KEEPER не тестировались.

## Артефакты выпуска 1.0.7 (31.12.2026)

- `QDone-1.0.7-universal.apk`: 160 638 954 байта, код `70`, SHA-256 `1a4929405ae4d8b708b50b1cf0a7b20bc3089828cab36c47d471d2df39d1af4e`.
- `QDone-1.0.7-arm64-v8a.apk`: 80 623 288 байт, код `2070`, SHA-256 `81435976616ea285098c45b078d8a3befbc51905be685090fad5a92ade4e0d5f`.
- Итоги — в `dist/qdone-1.0.7/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.7`, коды `70`/`2070`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `minSdk 24`, `targetSdk 36`, `debuggable=false`; `RECORD_AUDIO` присутствует, `INTERNET` и `SYSTEM_ALERT_WINDOW` отсутствуют; `libsqlite3.so`, `libonnxruntime.so`, `libonnxruntime4j_jni.so` во всех заявленных ABI и `libqdone_voice.so` на `arm64-v8a`, всего 8 нативных `.so` на ARM64; встроенные `voice_asr/en-ru-uk.tzf.qgz`, `voice_asr/silero_vad.onnx.qgz`, `manifest.json`, лицензии и уведомления присутствуют; `.qgz` хранятся без сжатия и совпадают по SHA-256 с закреплёнными gzip-ресурсами; сырых весов, `.qkeeper`, ключей и старых `.gz`/`.onnx`/`.tzf` нет; ZIP-целостность подтверждена; ARM64 ELF `PT_LOAD` выровнены на 16 КБ (`0x4000`/`0x10000`); `apksigner verify` (v2) и `zipalign -c -v 4`/`zipalign -c -P 16 -v 4` — успешно. Подписанный KEEPER Lite 0.20, формат `.qkeeper`, trust anchor и веса не менялись; физическое устройство и веса KEEPER не тестировались.

## Артефакты выпуска 1.0.6 (31.12.2026)

- `QDone-1.0.6-universal.apk`: 160 573 318 байт, код `69`, SHA-256 `de68255d27224f12b818c1aa9a8393da4b674c48ac6c65e79ceed3962fd68767`.
- `QDone-1.0.6-arm64-v8a.apk`: 80 623 188 байт, код `2069`, SHA-256 `98f87a115c51a3b8a003421a0fa32c3ad00eb53548d5214ae739e2173c789239`.
- Итоги — в `dist/qdone-1.0.6/SHA256SUMS.txt`. Оба APK: `com.qbix.qdone`, `1.0.6`, коды `69`/`2069`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `minSdk 24`, `targetSdk 36`, `debuggable=false`; `RECORD_AUDIO` присутствует, `INTERNET` и `SYSTEM_ALERT_WINDOW` отсутствуют; `libsqlite3.so`, `libonnxruntime.so`, `libonnxruntime4j_jni.so` во всех заявленных ABI и `libqdone_voice.so` на `arm64-v8a`; встроенные `voice_asr/en-ru-uk.tzf.qgz`, `voice_asr/silero_vad.onnx.qgz`, `manifest.json` и лицензии присутствуют, `.qgz` хранятся без сжатия и совпадают по SHA-256 с закреплёнными gzip-ресурсами; сырых весов, `.qkeeper`, ключей и старых `.gz`/`.onnx`/`.tzf` нет; ARM64 ELF `PT_LOAD` выровнены на 16 КБ (`0x4000`/`0x10000`); `apksigner verify` (v2) и `zipalign -c -v 4`/`zipalign -c -P 16 -v 4` — успешно. KEEPER Lite 0.16/0.19, `.qkeeper`, подпись и веса не менялись; физическое устройство и веса KEEPER не тестировались.

## Артефакты выпуска 1.0.5 (28.12.2026, история)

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
- Выпуск 1.0.8 перенесён в `main` обычным fast-forward без переписывания истории; аннотированный тег `v1.0.8` создан после проверки подписанных APK. Релизы 1.0.0–1.0.7 и их теги сохранены.
- Preview-ветка `preview/qdone-0.6` остаётся отдельной ветвью разработки с пакетом `com.volkoweb.qdone.preview.v3`.
