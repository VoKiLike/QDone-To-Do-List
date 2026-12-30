# TinyASR: закреплённая зависимость QDone

Это инструкция для сопровождающих код, не настройка пользователя. Кипер не
меняется: TinyASR распознаёт речь и передаёт редактируемый текст в существующий
чат. Сохранение задачи остаётся отдельным действием.

## Происхождение

- Runtime 0.1.0, C API v10, точный commit
  [c2e03f2](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84).
  Переход на Apache 2.0:
  [ded454f](https://github.com/dkaraush/tinyasr/commit/ded454fb883c967cbb970a866170ada4b7f85fc9).
  `android/app/src/main/cpp/tinyasr/vendor` содержит только исходники, заголовки,
  Cargo.toml, README и LICENSE из этого commit без изменения. Локальные
  Cargo.lock и QDONE_UPSTREAM.json соответственно закрепляют сборку без
  зависимостей и контрольные суммы всех 25 исходных файлов.
- Официальные веса
  [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR/tree/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239),
  revision 0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239, Apache 2.0. Только
  `en-ru-uk.tzf` (в сессии выбрать язык `ru`) и
  `silero_vad.onnx` (MIT). Веса не переквантованы и не переобучены.
- `android/app/src/main/assets/voice_asr/` содержит оба gzip-файла как
  `en-ru-uk.tzf.qgz` и `silero_vad.onnx.qgz`, необходимые лицензии и NOTICE.
  Расширение `.qgz` сохраняет исходные сжатые байты и SHA-256 и не даёт
  Android Gradle Plugin автоматически распаковать их при сборке APK.
  Никакой загрузки из Интернета на смартфоне; не включать
  tinylid, tinypar, float32 checkpoints или приватный KEEPER в APK.

| Файл | В gzip-ресурсе, байт | После распаковки, байт |
| --- | ---: | ---: |
| en-ru-uk.tzf | 33 400 935 | 38 257 705 |
| silero_vad.onnx | 1 936 861 | 2 204 103 |
| Итого | 35 337 796 | 40 461 808 |

`manifest.json` рядом с ресурсами фиксирует длину и SHA-256 каждого gzip и
распакованного файла. Их сумма на диске (APK-ресурсы и отдельные распакованные
файлы) составляет 75 799 604 байта, без нативных библиотек и ресурсов
приложения. Это не размер RAM. APK после сборки необходимо оценивать отдельно,
для Universal и ARM64.

## Проверка и восстановление

Из корня репозитория (Python 3.11+):

```bash
python3 tooling/voice_asr/verify_vendor.py
```

Команда работает офлайн, читает только публичные ASR-ресурсы и соответствующие
исходники. Проверяет список файлов, Git blob SHA-1, SHA-256 исходников,
лицензии, оба gzip SHA-256 и лимит, длину и SHA-256 распакованных данных.
Изменение хотя бы одного байта должно завершить её ненулевым кодом.

Для перевосстановления одного ресурса при подготовке репозитория использовать
только закреплённую revision (не `main`, не старую GPL revision); прямые URL:

- https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models/en-ru-uk.tzf.gz
- https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models/silero_vad.onnx.gz

Для исходников каждый путь в `QDONE_UPSTREAM.json` соответствует URL
`https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/<path>`.
Проверить хеши до замены существующих файлов, не клонировать весь набор
моделей. Это действия разработчика, а не этап запуска QDone.

## Опциональный native smoke на хосте

Для Linux x86_64 с Rust edition 2024, Cargo, C compiler и FFmpeg,
без устройства, без Android SDK и без модели KEEPER. Использовать неподписанные
исходники/ресурсы именно из рабочей копии. Синтетическая запись либо разрешённая
тестовая запись собственной русской фразы.

```bash
VENDOR="$PWD/android/app/src/main/cpp/tinyasr/vendor"
WORK="$(mktemp -d)"
export CARGO_TARGET_DIR="$WORK/target"
cargo test --manifest-path "$VENDOR/Cargo.toml" --offline --locked --features c-api
cargo build --manifest-path "$VENDOR/Cargo.toml" --offline --locked --release --features c-api
cc -std=c11 -O2 -Wall -Wextra -Werror -I "$VENDOR/include" \
  tooling/voice_asr/host_smoke.c "$CARGO_TARGET_DIR/release/libtinyasr.a" \
  -lm -ldl -lpthread -o "$WORK/host_smoke"
python3 tooling/voice_asr/verify_vendor.py --extract "$WORK/models"
ffmpeg -v error -i ./speech.wav -ac 1 -ar 16000 -f f32le "$WORK/speech.f32"
time "$WORK/host_smoke" "$WORK/models/en-ru-uk.tzf" \
  "$WORK/models/silero_vad.onnx" "$WORK/speech.f32"
```

Программа подаёт ровно 100 мс PCM на итерацию (без задержки реального времени),
выводит настоящие события C API и требует хотя бы одну финальную запись. Она
не оценивает качество диктовки и не заменяет тест на телефоне. Сравнение
длительности файла с временем обработки на данном хосте не переносится
автоматически на смартфон. В хостовой проверке не создаётся APK и не читаются
или изменяются веса KEEPER.
