# Как получать Preview без архивов

Рабочая ветка и отдельная папка. Не публикуйте локальные резервные копии, файлы задач, APK, фото, настройки среды или ключи. Для общего публичного репозитория содержимое Preview-ветки тоже публично: если это нежелательно, создайте отдельный приватный репозиторий команды.

## Один раз на Windows

После того как ветка `preview/qdone-0.6` появится на GitHub, выполните из папки существующего QDone:

```powershell
git fetch origin
git worktree add ../QDone-preview --track -b preview/qdone-0.6 origin/preview/qdone-0.6
cd ../QDone-preview
```

Команда не переключает исходную папку с `main`. Для следующих версий:

```powershell
git pull --ff-only
.\tooling\build_preview_v3.ps1
```

Если есть свои незакоммиченные правки, не сбрасывайте их. Сохраните изменения отдельным коммитом в другой ветке. Черновой PR нужен для просмотра различий, а не для получения APK. Не объединяйте с `main` до подтверждения.

## Сохраните подпись Preview

Берите один и тот же приватный тестовый keystore на каждой своей машине; храните его и резервную копию **вне Git**. Например, на компьютере с JDK:

```powershell
New-Item -ItemType Directory -Force "$HOME\.qdone-signing" | Out-Null
keytool -genkeypair -keystore "$HOME\.qdone-signing\preview.p12" -storetype PKCS12 -alias qdone-preview -keyalg RSA -keysize 3072 -validity 10000
```

Создавайте файл только если у вас ещё нет ключа, которым подписан установленный Preview. Перед сборкой в PowerShell 7:

```powershell
$env:QDONE_PREVIEW_KEYSTORE = "$HOME\.qdone-signing\preview.p12"
$env:QDONE_PREVIEW_KEY_ALIAS = 'qdone-preview'
$env:QDONE_PREVIEW_STORE_PASSWORD = Read-Host 'Пароль контейнера' -MaskInput
$env:QDONE_PREVIEW_KEY_PASSWORD = $env:QDONE_PREVIEW_STORE_PASSWORD
.\tooling\build_preview_v3.ps1
Remove-Item Env:QDONE_PREVIEW_STORE_PASSWORD, Env:QDONE_PREVIEW_KEY_PASSWORD
```

Без переменных используется локальная debug-подпись. Нельзя считать, что она совпадает с debug-ключом другого ПК или прежней среды. Для установленного V3 Preview сначала сверяйте публичные отпечатки сертификатов. Если текущий APK подписан другим недоступным ключом, сначала сохраните и проверьте экспорт его данных. Рабочий QDone не удаляйте. Ветки не двигают данные на телефоне; совместимость обновления определяют идентификатор пакета, подпись и номер версии.
