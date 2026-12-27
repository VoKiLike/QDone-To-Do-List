# Сборка и выпуск QDone 1.0.1

Документ описывает production-сборку Android-релиза 1.0.1+64 (патч KEEPER Lite поверх 1.0.0). Прежние инструкции Preview-ветки удалены из актуального дерева; при необходимости их можно найти в истории Git.

## Требования к сборочной среде

- Windows PowerShell 5.1+ (скрипты `tooling/*.ps1` и `docs/android-qa/*.ps1`), Python 3 для `docs/android-qa/inspect-apk.py`.
- Flutter `3.38.4` / Dart `3.10.3` (ограничение SDK задано в `pubspec.yaml`).
- JDK 17 (`JAVA_HOME`).
- Android SDK Platform 36, Build-Tools 36.0.0 с `apksigner.bat`, NDK `28.2.13676358`; переменная `ANDROID_SDK_ROOT` или `ANDROID_HOME`.
- Сеть нужна только для первичной загрузки зависимостей Gradle/pub; приложение и release-APK работают офлайн.

## Идентичность релиза

| Параметр | Значение |
|---|---|
| applicationId | `com.volkoweb.qdone` |
| Название приложения | `QDone` |
| Версия | `1.0.1` (`versionName`), pubspec `1.0.1+64` |
| versionCode | Universal `64`; ARM64 split `2064` (`64 + 2000`, Flutter 3.38.4) |
| minSdk / targetSdk | 24 / 36 |
| KEEPER Lite | включён (`qdoneKeeperLite=true`); ONNX Runtime `1.22.0`; модель 0.16 и контракт не менялись; веса в APK отсутствуют |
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

Ключ 1.0.0 — production-ключ (RSA 4096, `SHA256withRSA`, срок 10 000 дней), которым подписан и 1.0.1. Он не совпадает с сертификатами QDone 0.5.x и Preview-сборок, поэтому установка 1.0.1 поверх них невозможна без удаления старой версии; перенос данных — через экспорт/импорт JSON, см. [PHONE_0_5_12_TRANSFER_RU.md](PHONE_0_5_12_TRANSFER_RU.md). Обновление 1.0.1 поверх 1.0.0 совместимо (тот же пакет и ключ, versionCode выше) и не требует удаления.

## Команда сборки

PowerShell из корня релизного checkout:

```powershell
. "C:\Users\Кирилл\.qdone-release\release-signing.env.ps1"
.\tooling\build_release_1.0.1.ps1
```

Скрипт `tooling/build_release_1.0.1.ps1`:

1. Требует все четыре переменные `QDONE_RELEASE_*` и существующий keystore.
2. Выставляет `ORG_GRADLE_PROJECT_qdoneKeeperLite=true` и `ORG_GRADLE_PROJECT_qdoneProductionRelease=true`, удаляет Preview-флаги.
3. Выполняет `flutter pub get --enforce-lockfile`, `flutter analyze`, `flutter test`.
4. Передаёт Gradle явные свойства `--android-project-arg=qdoneKeeperLite=true` и `--android-project-arg=qdoneProductionRelease=true`, чтобы сборка KEEPER Lite не зависела от окружения Gradle-клиента.
5. Собирает Universal (`android-arm,android-arm64,android-x64`) с `--build-name=1.0.1 --build-number=64` и ARM64 split (`--split-per-abi --target-platform=android-arm64`).
6. Копирует APK в `dist/qdone-1.0.1/` под именами `QDone-1.0.1-universal.apk` и `QDone-1.0.1-arm64-v8a.apk`.
7. Запускает `docs/android-qa/verify-release-1.0.1.ps1` и сохраняет `SHA256SUMS.txt`.

Gradle-конфигурация в `android/app/build.gradle.kts` при `qdoneProductionRelease=true` требует production-подпись, KEEPER Lite и запрещает Preview-флаги. Без этих переменных локальная debug-сборка может использовать debug-подпись; она не предназначена для распространения.

## Проверка APK

Отдельно, без установки на устройство:

```powershell
.\docs\android-qa\verify-release-1.0.1.ps1 -Directory .\dist\qdone-1.0.1 `
  -ExpectedCertSha256 48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631
```

Скрипт проверяет:

- `apksigner verify --verbose --print-certs` и совпадение сертификата обоих APK с ожидаемым отпечатком;
- `applicationId=com.volkoweb.qdone`, `versionName=1.0.1`, `versionCode` `64`/`2064`;
- метку приложения и launcher-alias `QDone` (без `Preview`);
- `minSdk=24`, `targetSdk=36`, `debuggable=false`;
- отсутствие `android.permission.INTERNET` в release-манифесте;
- наличие ABI и нативных библиотек, включая `libonnxruntime.so` и `libonnxruntime4j_jni.so`, для каждого заявленного ABI;
- отсутствие в APK файлов `.onnx`, `.qkeeper`, `contract.json`, `tokenizer.json`, `BASE_MODEL_CARD.md`, `manifest.txt`, `manifest.sig`.

Ручная диагностика метаданных: `python docs/android-qa/inspect-apk.py <apk>` (скрипт читает бинарный манифест и ELF-заголовки, но не заменяет `apksigner`).

## Проверенный выпуск 27.12.2026

- `flutter analyze`: без замечаний.
- `flutter test`: 387 passed, 1 skipped (`All tests passed`).
- `:app:testReleaseUnitTest -PqdoneKeeperLite=true`: 26/26 (6 наборов, 0 failures).
- `QDone-1.0.1-universal.apk`: 122 464 886 байт, SHA-256 `7b72d1712d3f5839374f07ae8c5ea4be4df24cc86917b8242b273e1651a03991`.
- `QDone-1.0.1-arm64-v8a.apk`: 43 678 177 байт, SHA-256 `53909087336984703ce0f582bbc4fe397d0c36d91175cfd8543a0fc794a8de5c`.
- Оба APK: `com.volkoweb.qdone`, `1.0.1`, коды `64`/`2064`, подпись `CN=QDone Release, O=QBiX, C=RU`, SHA-256 `48932ef2…019631`; `libonnxruntime.so`/`libonnxruntime4j_jni.so` во всех ABI Universal и в ARM64; `INTERNET` отсутствует; веса, `.qkeeper` и ключи не включены.
- Host-проверка KEEPER Lite 0.16 (выполнена ранее на том же патче): подписанный `.qkeeper` 0.16 принят; обновление 0.9 → 0.16, восстановление после сбоя, откат и очистка прошли; повреждённый пакет отклонён; 12 специализированных сценариев — 11/12, два сквозных сценария UI/SQLite — 0 записей до сохранения, ровно 1 после.

**Границы проверки:** в этой среде телефон не был подключён (`adb devices` пуст), поэтому физическая приёмка **не выполнялась**. Не проверены на устройстве: обновление поверх 1.0.0 без удаления, сохранение установленной модели 0.16, создание задачи с приоритетом/энергией, уточнение, нераспознанная реплика, редактирование, однократное сохранение и явный отказ без записи до нажатия «Сохранить»; также установка `.qkeeper` через системный выбор файла, перенос данных, уведомления после длительной блокировки и синхронизация виджета. Их нужно пройти по [чек-листу приёмки](RELEASE_READINESS_RU.md).

## Артефакты и Git

- Папка `dist/` не коммитится; готовые APK и `SHA256SUMS.txt` прикладываются к выпуску отдельно.
- Релиз 1.0.1 выпущен из `main` (патч поверх 1.0.0), тег `v1.0.1` — аннотированный; история не переписывалась. Прежняя ветка `release/1.0.0` и тег `v1.0.0` остаются в Git.
- Preview-ветка `preview/qdone-0.6` остаётся отдельной ветвью разработки с пакетом `com.volkoweb.qdone.preview.v3`.
