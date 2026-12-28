# Проверка Android APK QDone 1.0.5

Новые production APK имеют `com.qbix.qdone`; версия и базовый код передаются в [verify-release.ps1](verify-release.ps1), а порядок переноса со старого ID описан [здесь](../ANDROID_QBIX_MIGRATION_RU.md).

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`), тот же ключ, что у 1.0.0.
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release.ps1 -Directory .\dist\qdone-1.0.5 -Version 1.0.5 -BaseCode 68 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.qbix.qdone`, `versionName=1.0.5`, `versionCode` (Universal `68`, ARM64 `2068`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, отсутствие `INTERNET`, внутренние компоненты namespace `com.volkoweb.qdone`, наличие `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI и отсутствие весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`).
3. **Выравнивание APK** — `zipalign -c -v 4 <apk>` для обоих APK (Build-Tools 36.0.0); проверка должна завершиться успешно.
4. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
5. **Установка на тестовом устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. QDone 1.0.5 с `com.qbix.qdone` устанавливается поверх 1.0.4 без удаления и отдельно от QDone 1.0.0–1.0.2 (`com.volkoweb.qdone`) и Preview; автоматического обновления поверх старого ID нет. Перенос данных — внешний экспорт/импорт JSON, старую установку не удалять до проверки новой ([инструкция](../ANDROID_QBIX_MIGRATION_RU.md)).
6. **Данные и системные функции** — проверить обновление с 1.0.4 с сохранением данных и установленной отдельно модели 0.19, переход с внешним JSON, запросы KEEPER к фактическому расписанию, группу из 2–5 задач и действие над сохранённой задачей с отдельным подтверждением, уточнение заголовка/категории/энергии и границы списка, уведомления после блокировки, виджет и установку `.qkeeper` 0.16 и отдельно подписанной 0.19 через системный выбор файла. Подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Ожидаемые значения 1.0.5

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.5-universal.apk` | 68 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 123 579 302 | `c1ecb0791ffeae67446af466bc1f65b169b0b4e21e26191665eff053c7b82692` |
| `QDone-1.0.5-arm64-v8a.apk` | 2068 | `arm64-v8a` | 44 006 157 | `ecdbd27558f4a66acd49ccded5fdbe3228a121941da0495b59fe8e572db1ff18` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
