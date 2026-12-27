# Проверка Android APK QDone 1.0.0

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку. Scripts и метаданные относятся к релизу `com.volkoweb.qdone` 1.0.0.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`).
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release-1.0.0.ps1 -Directory .\dist\qdone-1.0.0 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.volkoweb.qdone`, `versionName=1.0.0`, `versionCode` (Universal `63`, ARM64 `2063`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, отсутствие `INTERNET`, наличие `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI и отсутствие весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.sig`).
3. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
4. **Установка на тестовом устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. Обновление поверх установленного APK проверять только при совпадении package ID и сертификата и непонижающем versionCode; для 1.0.0 поверх QDone 0.5.12/Preview обновление невозможно из-за новой подписи (перенос — через экспорт/импорт JSON, см. [PHONE_0_5_12_TRANSFER_RU.md](../PHONE_0_5_12_TRANSFER_RU.md)).
5. **Данные и системные функции** — создать/импортировать задачи, проверить сохранение после перезапуска, уведомления после блокировки, виджет и установку `.qkeeper` 0.16 через системный выбор файла; подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Ожидаемые значения 1.0.0

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.0-universal.apk` | 63 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 122 284 662 | `a8827c736c8190bb1b0a71910162ee1e1547c95782b1d58ea48bbec0ecb52bd5` |
| `QDone-1.0.0-arm64-v8a.apk` | 2063 | `arm64-v8a` | 43 547 101 | `eadb2d89076b96d9b789bacb110d100ec6cd993d4d466e211bd4f436406e2320` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
