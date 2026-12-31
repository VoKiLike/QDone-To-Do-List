# Проверка Android APK QDone 1.0.8

Новые production APK имеют `com.qbix.qdone`; версия и базовый код передаются в [verify-release.ps1](verify-release.ps1), а порядок переноса со старого ID описан [здесь](../ANDROID_QBIX_MIGRATION_RU.md).

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`), тот же ключ, что у 1.0.0.
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.8 -Version 1.0.8 -BaseCode 71 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.qbix.qdone`, `versionName=1.0.8`, `versionCode` (Universal `71`, ARM64 `2071`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, наличие `INTERNET` для явной загрузки модели, `usesCleartextTraffic=false`, отсутствие `SYSTEM_ALERT_WINDOW` и `REQUEST_INSTALL_PACKAGES`, наличие `RECORD_AUDIO`, внутренние компоненты namespace `com.volkoweb.qdone`, наличие `libsqlite3.so`/`libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI, `libqdone_voice.so` и встроенных `voice_asr/*.qgz`/manifest/лицензий на ARM64, `zipalign`, и отсутствие посторонних весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`); допустимы только конкретные проверенные `.qgz` TinyASR/Silero.
3. **Выравнивание APK** — `zipalign -c -v 4 <apk>` и `zipalign -c -P 16 -v 4 <apk>` для обоих APK (Build-Tools 36.0.0); проверки должны завершиться успешно.
4. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
5. **Ручная приёмка владельцем на устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. QDone 1.0.8 с `com.qbix.qdone` устанавливается поверх 1.0.7 без удаления и отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview; автоматического обновления поверх старого ID нет. Перенос данных — внешний экспорт/импорт JSON, старую установку не удалять до проверки новой ([инструкция](../ANDROID_QBIX_MIGRATION_RU.md)).
6. **Данные и системные функции** — проверить обновление с 1.0.7 с сохранением данных и установленной отдельно модели 0.19/0.20/0.21, переход с внешним JSON, запросы KEEPER к фактическому расписанию, группу из 2–5 задач и действие над сохранённой задачей с отдельным подтверждением, уточнение заголовка/категории/энергии и границы списка, уведомления после блокировки, виджет и установку `.qkeeper` 0.16 и отдельно подписанных QBiX 0.19/0.20/0.21 через системный выбор файла. Проверить голосовой ввод QBiX Voice Spectrum на ARM64 и текстовый режим на остальных ABI. Подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Проверенные значения 1.0.8 (31.12.2026)

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.8-universal.apk` | 71 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 160965962 | `d869fa1c0d7f9ee410376861c82a908a521fd1dd9a649ec75190fb9fafb0c640` |
| `QDone-1.0.8-arm64-v8a.apk` | 2071 | `arm64-v8a` | 80835608 | `68f8201a4df7e16558dadbfd98d48280447c0954880bcb0ce2b7e21637370dac` |

## Проверенные значения 1.0.7 (31.12.2026)

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.7-universal.apk` | 70 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 160638954 | `1a4929405ae4d8b708b50b1cf0a7b20bc3089828cab36c47d471d2df39d1af4e` |
| `QDone-1.0.7-arm64-v8a.apk` | 2070 | `arm64-v8a` | 80623288 | `81435976616ea285098c45b078d8a3befbc51905be685090fad5a92ade4e0d5f` |

## Значения 1.0.6 (история)

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.6-universal.apk` | 69 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 160573318 | `de68255d27224f12b818c1aa9a8393da4b674c48ac6c65e79ceed3962fd68767` |
| `QDone-1.0.6-arm64-v8a.apk` | 2069 | `arm64-v8a` | 80623188 | `98f87a115c51a3b8a003421a0fa32c3ad00eb53548d5214ae739e2173c789239` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
