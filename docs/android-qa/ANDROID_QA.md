# Проверка Android APK QDone 1.0.4

Новые production APK имеют `com.qbix.qdone`; версия и базовый код передаются в [verify-release.ps1](verify-release.ps1), а порядок переноса со старого ID описан [здесь](../ANDROID_QBIX_MIGRATION_RU.md).

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`), тот же ключ, что у 1.0.0.
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.4 -Version 1.0.4 -BaseCode 67 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.qbix.qdone`, `versionName=1.0.4`, `versionCode` (Universal `67`, ARM64 `2067`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, отсутствие `INTERNET`, внутренние компоненты namespace `com.volkoweb.qdone`, наличие `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI и отсутствие весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`).
3. **Выравнивание APK** — `zipalign -c -v 4 <apk>` для обоих APK (Build-Tools 36.0.0); проверка должна завершиться успешно.
4. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
5. **Установка на тестовом устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. QDone 1.0.4 с `com.qbix.qdone` устанавливается поверх 1.0.3 без удаления и отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview; автоматического обновления поверх старого ID нет. Перенос данных — внешний экспорт/импорт JSON, старую установку не удалять до проверки новой ([инструкция](../ANDROID_QBIX_MIGRATION_RU.md)).
6. **Данные и системные функции** — проверить обновление с 1.0.3 с сохранением данных и модели 0.16, переход с внешним JSON, запросы KEEPER к фактическому расписанию, группу из 2–5 задач и действие над сохранённой задачей с отдельным подтверждением, уведомления после блокировки, виджет и установку `.qkeeper` 0.16 через системный выбор файла. Подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Ожидаемые значения 1.0.4

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.4-universal.apk` | 67 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 123 562 918 | `7221f7e928b2d6de24022b31b4d08d19155d510a83fd2b03a23a269561444c4a` |
| `QDone-1.0.4-arm64-v8a.apk` | 2067 | `arm64-v8a` | 44 006 157 | `ca6e1c5ce9b30d66b1c9c0443c5d05e723552785c6642cdcc5bc895c58b0f312` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
