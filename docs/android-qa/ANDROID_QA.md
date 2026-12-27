# Проверка Android APK QDone 1.0.3

Новые production APK имеют `com.qbix.qdone`; версия и базовый код передаются в [verify-release.ps1](verify-release.ps1), а порядок переноса со старого ID описан [здесь](../ANDROID_QBIX_MIGRATION_RU.md).

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`), тот же ключ, что у 1.0.0.
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.3 -Version 1.0.3 -BaseCode 66 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.qbix.qdone`, `versionName=1.0.3`, `versionCode` (Universal `66`, ARM64 `2066`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, отсутствие `INTERNET`, внутренние компоненты namespace `com.volkoweb.qdone`, наличие `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI и отсутствие весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`).
3. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
4. **Установка на тестовом устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. QDone 1.0.3 с `com.qbix.qdone` устанавливается отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview; автоматического обновления поверх старого ID нет. Перенос данных — внешний экспорт/импорт JSON, старую установку не удалять до проверки новой ([инструкция](../ANDROID_QBIX_MIGRATION_RU.md)).
5. **Данные и системные функции** — проверить переход с внешним JSON, сохранение базы и модели 0.16, запросы KEEPER к фактическому расписанию, группу из 2–5 задач с отдельным сохранением, уведомления после блокировки, виджет и установку `.qkeeper` 0.16 через системный выбор файла. Подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Ожидаемые значения 1.0.3

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.3-universal.apk` | 66 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 123 366 138 | `4a244d5f2c414c43254a7c32212937782871e1e96a66f85244c1b9d682bb4777` |
| `QDone-1.0.3-arm64-v8a.apk` | 2066 | `arm64-v8a` | 43 940 453 | `79ad15cf6ac1a0ae748ad3d908c48b14305144bb4feb74d3222313027fe65b21` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
