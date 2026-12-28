# Сборка MobileTranscribeAction (macOS и GitHub Actions)

Проект собирается в два шага: локальная подготовка/сборка на macOS (`scripts/build-ios.sh`) и упаковка unsigned IPA. В GitHub Actions тот же скрипт запускается на `macos-15`. На Windows собрать iOS-приложение нельзя (нужны macOS SDK и Xcode); для Windows см. [WINDOWS.md](WINDOWS.md).

## Что получается на выходе

- `dist/MobileTranscribeAction.ipa` — unsigned IPA (без подписи; подписывается Apple ID пользователя через Sideloadly/AltStore).
- `dist/MobileTranscribeAction-CorrespondingSource.zip` — соответствующий исходный код для GPL-3.0-or-later: исходники проекта, upstream TinyASR закреплённого commit и распакованные модели.
- `dist/build.log` — лог `xcodebuild`.
- `dist/rust-native-libs.log` — вывод `--print native-static-libs` при сборке Rust-библиотеки.

В артефакт GitHub Actions `MobileTranscribeAction-iOS` попадают IPA и zip с соответствующим исходным кодом; лог сборки загружается отдельным артефактом `MobileTranscribeAction-build-log` (если файл существует).

## Требования для локальной сборки на macOS

- macOS с Xcode 15+ (проверено на `macos-15` в CI; локально подойдёт Xcode 15/16) и установленными Command Line Tools (`xcode-select --install`).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
- Rust через [rustup](https://rustup.rs/) и цель `aarch64-apple-ios`:

  ```bash
  rustup default stable
  rustup update stable
  rustup target add aarch64-apple-ios
  ```

- `git`, `curl`, `gzip`, `xxd`, `shasum` (есть в стандартной macOS).
- Python 3 — только для статической проверки (`scripts/verify.sh`), не для сборки.

## Модели

Модели не коммитятся в git (`Vendor/Models/*` игнорируется, кроме `.gitkeep`). Они скачиваются во время сборки и встраиваются в бандл как folder resource (`Models/en-ru-uk.tzf`, `Models/silero_vad.onnx`), поэтому приложение работает в авиарежиме.

```bash
bash scripts/download-models.sh
```

Скрипт:

1. Скачивает с Hugging Face `TelegramMessenger/TinyASR` файлы `en-ru-uk.tzf.gz` и `silero_vad.onnx.gz` в кэш `.build/model-cache`.
2. Проверяет размер и SHA-256 gzip-файлов, целостность через `gzip -t`.
3. Распаковывает `gzip -dc` в `Vendor/Models/`, проверяет размеры, SHA-256, сигнатуру TZF `545a46` у `en-ru-uk.tzf` и непустоту `silero_vad.onnx`.
4. Записывает фактические хеши и URL/пин в `Vendor/Notices/Model-SHA256.txt` (файл генерируется и игнорируется git).

Закреплённые значения:

| Файл | Размер, байт | SHA-256 |
|---|---:|---|
| `en-ru-uk.tzf.gz` | 33 400 935 | `5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53` |
| `en-ru-uk.tzf` | 38 257 705 | `78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69` |
| `silero_vad.onnx.gz` | 1 936 861 | `4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13` |
| `silero_vad.onnx` | 2 204 103 | `f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31` |

`scripts/build-ios.sh` вызывает `scripts/download-models.sh` автоматически; отдельный запуск нужен, только если модели готовятся заранее.

На Windows модели можно подготовить локально (для проверок/ручного изучения, но не для сборки IPA):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\download-models.ps1
```

## Сборка на macOS

Из корня проекта:

```bash
bash scripts/build-ios.sh
```

Скрипт делает следующее:

1. Проверяет наличие `git`, `curl`, `cargo`, `rustup`, `xcodegen`, `xcodebuild`; при необходимости добавляет Rust target `aarch64-apple-ios`.
2. Клонирует upstream TinyASR в `.build/upstream-tinyasr` (`--filter=blob:none`, sparse-checkout `src` и `include`), закрепляет commit `39021c5372df3d311c9968583c60331e03ab097b` и сверяет `git rev-parse HEAD`.
3. Сверяет `Vendor/include/tinyasr.h` с `include/tinyasr.h` закреплённого commit (и с закреплённым SHA-256 заголовка); при расхождении останавливается. Копирует `include/tinyasr.h` в `Vendor/include/` и `LICENSE` в `Vendor/Notices/TinyASR-LICENSE.txt`.
4. Скачивает и проверяет модели (`scripts/download-models.sh`).
5. Собирает статическую библиотеку:

   ```bash
   IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo rustc --release --target aarch64-apple-ios --features c-api -- --print native-static-libs
   ```

   Копирует `libtinyasr.a` в `Vendor/lib/libtinyasr.a` и проверяет `lipo -info` (должна быть архитектура `arm64`).
6. Генерирует Xcode-проект: `xcodegen generate --spec project.yml`.
7. Собирает unsigned-приложение:

   ```bash
   xcodebuild -project MobileTranscribeAction.xcodeproj -scheme MobileTranscribeAction \
     -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
     -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
     ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build
   ```

   Вывод пишется в `dist/build.log` (`set -o pipefail`, поэтому ошибка сборки останавливает скрипт).
8. Проверяет собранный `.app` (`build/Build/Products/Release-iphoneos/MobileTranscribeAction.app`):
   - исполняемый файл существует и имеет архитектуру ARM64 (`file`);
   - `Models/en-ru-uk.tzf` и `Models/silero_vad.onnx` присутствуют, их размеры и SHA-256 совпадают с закреплёнными;
   - `Info.plist`: `CFBundleIdentifier = com.personal.MobileTranscribeAction`, непустой `NSMicrophoneUsageDescription`, отсутствует `NSSpeechRecognitionUsageDescription`;
   - присутствуют непустые метаданные App Intents (`Metadata.appintents` или `*.actionsdata`); если путь не найден — выводится диагностика и сборка падает;
   - в бинарнике/метаданных есть следы `StartDictationIntent`, `DictationShortcuts`, `TinyASR` (поиск по бинарнику, метаданным и `nm`);
   - `otool -L` не содержит `Speech.framework`, в бинарнике нет строк `SFSpeech` (запрещённая технология).
9. Упаковывает unsigned IPA: `ditto` в `dist/Payload/MobileTranscribeAction.app`, `/usr/bin/zip -qry`, удаление `Payload`, проверка `unzip -tq` и наличия обоих файлов моделей в `unzip -l`.
10. Собирает `dist/MobileTranscribeAction-CorrespondingSource.zip`: `App`, `Config`, `docs`, `scripts`, `project.yml`, `README.md`, `REPORT.md`, `LICENSE` (если есть), `.gitignore`, `.github`, `Vendor/Notices`, `Vendor/Models`, `Vendor/include` и upstream `src`, `include`, `Cargo.toml`, `LICENSE`, `README.md` закреплённого commit (`Cargo.lock` в upstream отсутствует — зависимостей у библиотеки нет). Проверяет целостность zip и наличие ключевых файлов.

## GitHub Actions

Workflow `.github/workflows/build-ios.yml` (`Build iOS IPA`):

- запускается вручную (`workflow_dispatch`) и по `push` в `main`;
- `permissions: contents: read`, без секретов, подписей и публикаций;
- job `build` на `macos-15`, timeout 35 минут;
- ставит/проверяет Rust (`stable`, target `aarch64-apple-ios`) и `xcodegen` (`brew install xcodegen`, если не установлен);
- запускает `bash scripts/build-ios.sh`;
- загружает артефакт `MobileTranscribeAction-iOS` с `dist/MobileTranscribeAction.ipa` и `dist/MobileTranscribeAction-CorrespondingSource.zip` (`if-no-files-found: error`, хранение 14 дней);
- при `always()` загружает `dist/build.log` как `MobileTranscribeAction-build-log` (`if-no-files-found: ignore`).

Для бесплатных macOS-минут GitHub Actions репозиторий должен быть публичным. Помощник для создания публичного репозитория на Windows: `scripts/setup-windows.ps1` (описание — в [WINDOWS.md](WINDOWS.md)).

## Открыть проект в Xcode

После того как подготовлены upstream, модели и `libtinyasr.a` (проще всего один раз выполнить `bash scripts/build-ios.sh` или шаги 1–6 вручную):

```bash
xcodegen generate --spec project.yml
open MobileTranscribeAction.xcodeproj
```

`MobileTranscribeAction.xcodeproj` генерируется XcodeGen и игнорируется git. Для открытия в Xcode нужны существующие `Vendor/Models`, `Vendor/lib/libtinyasr.a` и `Config/Info.plist`; без них XcodeGen/сборка не пройдут. В CI подпись отключена параметром `CODE_SIGNING_ALLOWED=NO`. Для установки через Xcode см. [инструкцию для Mac](MACOS.md), для запуска на устройстве подписывайте готовый IPA через Sideloadly/AltStore (см. `docs/WINDOWS.md`) либо настройте свою команду/профиль в Xcode вручную.

## Статическая проверка

Кроссплатформенный скрипт `scripts/verify.py` (без сети) проверяет согласованность исходников, `Info.plist`, `project.yml`, workflow, `.gitignore`, закреплённые хеши моделей и заголовка, отсутствие запрещённых технологий (`Speech.framework`, `SFSpeech*`, сетевых API, записи аудио в файлы и т. п.) и печатает номера строк ключевых компонентов.

```bash
bash scripts/verify.sh        # macOS/Linux
python3 scripts/verify.py     # напрямую
```

На Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify.ps1
```

Код возврата 0 — все проверки прошли, 1 — есть ошибки.

## Ограничения

- IPA **unsigned**: без `codesign`/provisioning profile. Установка возможна только после переподписи своим Apple ID (Sideloadly/AltStore) или ручной подписи в Xcode; бесплатная подпись Apple ID действует 7 дней и требует повторной переподписи.
- Компиляция возможна только на macOS с Xcode и Rust target `aarch64-apple-ios`; на Windows локально доступны только статическая проверка и (опционально) скачивание моделей.
- Модели не хранятся в git и скачиваются при каждой чистой сборке CI; нужен доступ к Hugging Face. При несовпадении размера/SHA-256 сборка останавливается с понятной ошибкой.
- Целевая платформа — iOS 17.0+, только iPhone (`TARGETED_DEVICE_FAMILY: "1"`), архитектура `arm64`.
- Приложение не использует сеть, Apple Speech (`Speech.framework`/`SFSpeechRecognizer`), запись аудио в файлы и авто-вставку в другие приложения (iOS не позволяет); финальный текст копируется в `UIPasteboard.general.string`, вставка — вручную.
- Проверки в CI подтверждают состав бандла, модели, метаданные App Intents и отсутствие запрещённых зависимостей, но не заменяют проверку реального распознавания и микрофона на физическом устройстве.
- Исходники TinyASR и модели распространяются под GPL-3.0-or-later; при распространении IPA/приложения сохраняйте `Vendor/Notices/` и соответствующий исходный код (`MobileTranscribeAction-CorrespondingSource.zip`).

## Типичные ошибки сборки

- `xcodegen: command not found` — `brew install xcodegen` (в CI ставится автоматически).
- `can't find crate for core` / нет target — `rustup target add aarch64-apple-ios`.
- `Vendor/include/tinyasr.h отличается...` — локальный заголовок не совпадает с закреплённым upstream commit; восстановите его из commit `39021c5372df3d311c9968583c60331e03ab097b`.
- `SHA-256 ... не совпал` — повреждённая загрузка/изменение файла на Hugging Face; повторите запуск, при повторе проверьте прокси/сеть. Кэш лежит в `.build/model-cache`.
- `Метаданные App Intents не найдены` — проверьте, что `App/Intents/DictationIntents.swift` содержит `StartDictationIntent` и `AppShortcutsProvider`/`AppShortcut`, и что Xcode в CI поддерживает извлечение метаданных App Intents (Xcode 15+/16 на `macos-15`). Скрипт печатает диагностику содержимого бандла.
- `libtinyasr.a не содержит arm64` — проверьте, что Rust собирался с `--target aarch64-apple-ios` и `IPHONEOS_DEPLOYMENT_TARGET=17.0`.
