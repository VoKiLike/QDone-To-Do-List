# Проверка Android APK QDone 1.0.1

Новые production APK имеют `com.qbix.qdone`; версия/код подаются в [verify-release.ps1](verify-release.ps1), а порядок переноса описан [здесь](../ANDROID_QBIX_MIGRATION_RU.md). Ниже — исторические сведения о 1.0.1.

Проверка выполняется на хосте до установки на устройство и не заменяет физическую приёмку. Скрипты и метаданные относятся к релизу `com.volkoweb.qdone` 1.0.1.

## Обязательные проверки

1. **Подпись и целостность** — `apksigner verify --verbose --print-certs <apk>`. Оба APK должны иметь сертификат SHA-256 `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631` (`CN=QDone Release, O=QBiX, C=RU`), тот же ключ, что у 1.0.0.
2. **Метаданные и офлайн-режим** — `python docs/android-qa/inspect-apk.py <apk>` или автоматически:
   `.\docs\android-qa\verify-release-1.0.1.ps1 -Directory .\dist\qdone-1.0.1 -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`.
   Проверяются `applicationId=com.volkoweb.qdone`, `versionName=1.0.1`, `versionCode` (Universal `64`, ARM64 `2064`), метка `QDone`, `minSdk 24`, `targetSdk 36`, `debuggable=false`, отсутствие `INTERNET`, наличие `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех заявленных ABI и отсутствие весов/ключей (`.onnx`, `.qkeeper`, `tokenizer.json`, `contract.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`).
3. **Целостность файлов** — `SHA256SUMS.txt` рядом с APK; сравнить хеши перед передачей. `SHA256SUMS.txt` подтверждает целостность файла, но не подпись.
4. **Установка на тестовом устройстве** — `adb install <apk>` на выделенном тестовом телефоне/эмуляторе. Обновление поверх установленного APK проверять только при совпадении package ID и сертификата и непонижающем versionCode: 1.0.1 штатно ставится поверх 1.0.0 без удаления. Для 1.0.1 поверх QDone 0.5.12/Preview обновление невозможно из-за другой подписи (перенос — через экспорт/импорт JSON, см. [PHONE_0_5_12_TRANSFER_RU.md](../PHONE_0_5_12_TRANSFER_RU.md)).
5. **Данные и системные функции** — на 1.0.1 проверить обновление поверх 1.0.0 с сохранением базы и модели 0.16, создание задачи с приоритетом/энергией, уточнение, нераспознанную реплику, редактирование, однократное сохранение и отсутствие записи до нажатия «Сохранить»; также уведомления после блокировки, виджет и установку `.qkeeper` 0.16 через системный выбор файла. Подробный чек-лист — [RELEASE_READINESS_RU.md](../RELEASE_READINESS_RU.md).

## Ожидаемые значения 1.0.1

| APK | versionCode | ABI | Размер (байт) | SHA-256 |
|---|---:|---|---:|---|
| `QDone-1.0.1-universal.apk` | 64 | `armeabi-v7a`, `arm64-v8a`, `x86_64` | 122 464 886 | `7b72d1712d3f5839374f07ae8c5ea4be4df24cc86917b8242b273e1651a03991` |
| `QDone-1.0.1-arm64-v8a.apk` | 2064 | `arm64-v8a` | 43 678 177 | `53909087336984703ce0f582bbc4fe397d0c36d91175cfd8543a0fc794a8de5c` |

Инструмент `inspect-apk.py` читает бинарный манифест и ELF-заголовки без Android SDK и **не проверяет криптографическую подпись**; окончательная проверка подписи — только `apksigner`.
