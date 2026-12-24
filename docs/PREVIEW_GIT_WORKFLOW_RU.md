# Рабочая ветка, сборка и подпись Preview

**Ветка:** `preview/qdone-0.6`. **Пакет Android:** `com.volkoweb.qdone.preview.v3`. Эти параметры независимы: выбор Git-ветки сам по себе не меняет Android applicationId. Для сборки используйте штатный скрипт, а не произвольный `flutter build apk` с настройками по умолчанию.

## Получить изменения без архива

Если папка Preview уже есть, перейдите в неё. Если нет, из локального клона сделайте `git fetch origin`; для первого создания — `git worktree add --track -b preview/qdone-0.6 ../QDone-preview origin/preview/qdone-0.6`. Если локальная ветка уже существует, используйте `git worktree list`, откройте нужную папку, не создавайте дубликат.

Перед обновлением:
```powershell
git branch --show-current
git status --short --branch
```
Ожидается **preview/qdone-0.6**, без локальных изменений. Иначе остановитесь и сохраните свою работу отдельно; не применяйте reset/force-push. Если коммит уже на GitHub, достаточно `git pull --ff-only origin preview/qdone-0.6`. Если получен новый **git bundle**, выполните в папке Preview (PowerShell):

```powershell
$bundle = "$HOME\Downloads\QDone-0.6-preview11.bundle" # укажите реальное расположение
git bundle verify $bundle
git ls-remote $bundle refs/heads/preview/qdone-0.6
git fetch $bundle refs/heads/preview/qdone-0.6
git rev-parse FETCH_HEAD
```

Сверьте полный commit SHA с сообщением передачи. `git bundle verify` проверяет формат и базовые коммиты, а не авторство. Только если SHA совпал и рабочая копия чиста: `git merge --ff-only FETCH_HEAD`. При расхождении истории сохранить обе ветви и сравнить изменения; не перезаписывать remote. В Windows PowerShell проверяйте код возврата каждой Git-команды при запуске последовательности. После проверок отправлять **только** `git push origin HEAD:refs/heads/preview/qdone-0.6`. Не использовать автоматический merge в main, force-push, теги и публикацию релиза.

## Подготовить среду и подписать

Нужны Flutter с Dart, поддерживающим ограничение в [pubspec.yaml](../pubspec.yaml), JDK 17, Android SDK (platform 36, build-tools с apksigner, NDK 28.2.13676358) и Python для проверки APK. Укажите `ANDROID_SDK_ROOT` на корень SDK. Android Studio и эмулятор **не обязательны для сборки**; реальный телефон нужен для приёмки. Не обновляйте зависимости в той же правке без причины: сборщик использует lock-файл.

Используйте **тот же сертификат**, которым подписан установленный Preview. Ключ, alias и секреты задаются локально через `QDONE_PREVIEW_KEYSTORE`, `QDONE_PREVIEW_KEY_ALIAS`, `QDONE_PREVIEW_STORE_PASSWORD`, `QDONE_PREVIEW_KEY_PASSWORD`. Храните keystore вне Git. Не присылайте пароль или файл ключа. Если ни одной переменной нет, текущий Gradle использует локальную debug-подпись. Новый debug keystore другого ПК не равен предыдущему.

Для закрытой сборки Preview с локальным движком Кипера включите параметр ниже. Веса не вшиваются: после первой установки их импортируют отдельно; обновление с тем же идентификатором, подписью и ABI не требует удаления приложения.

В Windows из корня Preview:
```powershell
$env:ORG_GRADLE_PROJECT_qdoneKeeperLite='true'
.\tooling\build_preview_v3.ps1
```
В Linux: `ORG_GRADLE_PROJECT_qdoneKeeperLite=true bash tooling/build_preview_v3.sh`. Скрипт проверяет окружение, запускает анализ и Flutter-тесты и собирает полный APK плюс три отдельных APK (**arm64-v8a**, **armeabi-v7a**, **x86_64**). Не устанавливайте их по очереди: нужен **один** APK. Для чистой установки без выбора процессора берите Universal. Если установлен APK split, предпочтительнее обновлять тем же ABI: Flutter 3.38.4 присваивает split больший versionCode, чем Universal того же выпуска. Скрипты лежат в [tooling](../tooling); [проверки APK](android-qa) читают реальные манифесты, ABI и сертификаты.

## Проверить, прежде чем установить

1. Убедитесь, что получены четыре файла и SHA256SUMS. Сверьте package ID, versionName и versionCode из APK с текущей версией. Для Preview 11 это `com.volkoweb.qdone.preview.v3`, `0.6.0-preview.11`; versionCode: Universal 2067, ARMv7 3067, ARM64 4067, x86_64 6067.
2. Выполните `apksigner verify --verbose --print-certs <файл.apk>` для выбранного нового и ранее установленного Preview APK. Совпадение отпечатков *между четырьмя новыми APK* ещё не означает, что отпечаток равен старому. Публичный отпечаток не является секретным ключом.
3. Проверьте обновление поверх Preview с синтетическими задачами, затем вручную на телефоне. Несовместимая подпись, иной пакет или попытка понизить номер версии — стоп, не повод удалять рабочий QDone. Не переходите со split на Universal того же выпуска без проверки фактического versionCode: такой переход может быть запрещён как downgrade. По необходимости используйте [перенос через JSON](PHONE_0_5_12_TRANSFER_RU.md).
4. **Для production отдельный процесс.** Не выдавайте Preview/debug-подпись за подпись обычного QDone: production-конфигурация релиза в этой ветке требует отдельной проверки/настройки. Не выпускать v1.0.0 и не менять main без команды владельца.
