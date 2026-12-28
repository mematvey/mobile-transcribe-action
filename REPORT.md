# Отчёт: MobileTranscribeAction (исправление результата предыдущей задачи)

Дата: 28 декабря 2026 г.
Новый каталог проекта: `mobile_transcribe_action`
Предыдущий проект `mobile_transcribe` не изменялся; рабочая папка `ideas-transcribe` и личные данные не изменялись и не читались.

## Итог

Создан отдельный минимальный iOS-проект **MobileTranscribeAction**: нативный SwiftUI-экран диктовки, реально подключённые `AppIntent` + `AppShortcutsProvider`, запись с микрофона через `AVAudioEngine` в in-memory PCM-буфер, локальное распознавание через настоящую C API TinyASR v10 с закреплённым пакетом **en-ru-uk**, финальный проход и копирование итогового текста в `UIPasteboard.general.string`.

В новом проекте **нет** `Speech.framework`, `SFSpeechRecognizer`, облачного/серверного fallback, сетевых запросов, записи аудиофайлов, диктофона с архивом/историей и экспорта/шеринга. Вся перечисленная функциональность старого результата заменена, а не замаскирована.

## Субагенты MultiTool

Три реальных субагента запускались параллельно в фоне; файлы между ними разделены, интеграцию и проверку выполнил главный агент.

1. **Интеграция TinyASR и модель**
   - `App/TinyASR/TinyASREngine.swift`, `Vendor/include/tinyasr.h`, `Vendor/Notices/TinyASR-LICENSE.txt`, `Vendor/Notices/Sources.txt`, `docs/TINYASR.md`.
2. **App Intents, запись и буфер**
   - `App/Intents/DictationIntents.swift`, `App/Intents/DictationLaunchCenter.swift`, `App/Audio/AudioCaptureController.swift`, `App/Audio/PCMBuffer.swift`, `App/Model/DictationViewModel.swift`.
3. **Сборка, CI и Windows**
   - `project.yml`, `.github/workflows/build-ios.yml`, `.gitignore`, `scripts/build-ios.sh`, `scripts/download-models.sh`, `scripts/download-models.ps1`, `scripts/verify.py`, `scripts/verify.ps1`, `scripts/verify.sh`, `scripts/setup-windows.ps1`, `docs/BUILD.md`, `docs/WINDOWS.md`.

Главный агент написал `App/MobileTranscribeActionApp.swift`, `App/DictationView.swift`, `App/Shared/DictationLanguage.swift`, `Config/Info.plist`, `README.md`, `REPORT.md`, корневой `LICENSE`; исправил найденные при интеграции проблемы (см. ниже).

## Обязательные компоненты: пути и строки

| Компонент | Файл и строка | Что подтверждает |
|---|---|---|
| `AppIntent` | `App/Intents/DictationIntents.swift:5` | `struct StartDictationIntent: AppIntent` |
| Открытие приложения интентом | `App/Intents/DictationIntents.swift:10` | `static var openAppWhenRun: Bool = true` |
| Старт диктовки из интента | `App/Intents/DictationIntents.swift:12-15` | `perform()` вызывает `DictationLaunchCenter.shared.requestStart()` |
| `AppShortcutsProvider` | `App/Intents/DictationIntents.swift:19` | `struct DictationShortcuts: AppShortcutsProvider` |
| `AppShortcut` и фразы | `App/Intents/DictationIntents.swift:22`, `:25` | `AppShortcut(intent: StartDictationIntent(), phrases: [... \(.applicationName)])` |
| Передача запроса старта | `App/Intents/DictationLaunchCenter.swift:8`, `:20`, `:32` | потокобезопасные `requestStart()` и `consumePendingStart()` |
| Экран диктовки | `App/DictationView.swift:8`; `App/MobileTranscribeActionApp.swift:4`, `:7-8` | единственный экран открывается как корневой `WindowGroup` |
| Активация сцены / запись | `App/DictationView.swift:32`, `:131`; `App/Model/DictationViewModel.swift:67`, `:97`, `:113` | при `scenePhase == .active` забирается pending-запрос, запрашивается микрофон и стартует запись |
| URL-fallback | `App/DictationView.swift:35`; `App/Model/DictationViewModel.swift:86`; `Config/Info.plist:32` | `multitranscribe://dictate` → экран диктовки и старт записи |
| Остановка / отмена / повтор | `App/DictationView.swift:120`, `:152`; `App/Model/DictationViewModel.swift:144`, `:163`, `:196` | кнопки «Остановить и распознать», «Отмена», «Копировать ещё раз» |
| Запись и PCM | `App/Audio/AudioCaptureController.swift:24`, `:35`, `:56`, `:62`, `:101` | `AVAudioEngine`, `AVAudioConverter` в 16 кГц mono Float32, tap, идемпотентный `stop()` |
| In-memory буфер | `App/Audio/PCMBuffer.swift:6`, `:13`, `:29`, `:42` | `[Float]` в памяти, NSLock, без файлов и диска |
| Интеграция TinyASR | `App/TinyASR/TinyASREngine.swift:24`, `:61`, `:87`, `:116`, `:127`, `:139`, `:148` | обёртка над реальным C API; модель загружается из `Bundle.main.resourceURL/Models/` |
| Модель en-ru-uk | `App/TinyASR/TinyASREngine.swift:26-27`, `:70`, `:81`, `:99` | `en-ru-uk.tzf`, `silero_vad.onnx`, `tinyasr_load_file`, `tinyasr_set_threads`, `tinyasr_session_new` |
| Потоковый push / финал | `App/TinyASR/TinyASREngine.swift:121`, `:132`, `:139`, `:50`, `:54` | `tinyasr_session_push`, `tinyasr_session_finish`, `tinyasr_session_free`, `tinyasr_free`; разбор `commit`/`replace`/`partial` в `:165`, рендер в `:194` |
| Финальное копирование | `App/Model/DictationViewModel.swift:155`, `:158`, `:260`, `:272` | после `engine.finish()` результат передаётся в `completeWithFinalText`, где выполняется `UIPasteboard.general.string = trimmed` |
| Ручное повторное копирование | `App/Model/DictationViewModel.swift:196`, `:199` | дополнительная кнопка копирования уже готового финального текста |
| Info.plist | `Config/Info.plist:40`, `:32` | `NSMicrophoneUsageDescription`, URL-схема `multitranscribe`; `NSSpeechRecognitionUsageDescription` отсутствует |
| Xcode-проект | `project.yml:16-18`, `:26`, `:29` | `Vendor/Models` и `Vendor/Notices` как folder resources, bridging header `Vendor/include/tinyasr.h`, линковка `-ltinyasr -liconv` и Security/CoreFoundation/Foundation |
| CI для IPA | `.github/workflows/build-ios.yml:3`, `:10`, `:26`, `:30`, `:33` | `workflow_dispatch`/push в `main`, `macos-15`, `scripts/build-ios.sh`, артефакт `MobileTranscribeAction-iOS` с IPA и corresponding source |
| Проверки в сборке | `scripts/build-ios.sh:125`, `:148-149`, `:162`, `:213`, `:218-224`, `:234`, `:239-240` | `xcodebuild`; SHA-256 моделей в `.app`; метаданные App Intents; следы `StartDictationIntent`/`DictationShortcuts`/`TinyASR`; отсутствие `Speech.framework`/`SFSpeech`; упаковка IPA и наличие моделей в zip |
| GPL corresponding source | `scripts/build-ios.sh:272`, `:284-285` | архив upstream-исходников закреплённого commit и моделей рядом с IPA |

## TinyASR: реальные upstream-исходники и модель

- Upstream: <https://github.com/dkaraush/tinyasr>, закреплённый commit `39021c5372df3d311c9968583c60331e03ab097b` (`tinyasr_version() == 10`, один язык на сессию).
- `Vendor/include/tinyasr.h` и `Vendor/Notices/TinyASR-LICENSE.txt` сверены с upstream по SHA-256:
  - заголовок: `33784b10f073947805fd4b878febd8b8761c92ba17a71a010de19cae32b4b073`;
  - лицензия GPL-3.0-or-later: `230184f60bae2feaf244f10a8bac053c8ff33a183bcc365b4d8b876d2b7f4809`.
- На Windows локально (в temporary-клоне upstream) выполнена реальная сборка `cargo build --release --features c-api` — успешно, получен `tinyasr.lib` (15 842 406 байт). Probe-программа загрузила **настоящие** `en-ru-uk.tzf` и `silero_vad.onnx` через `tinyasr_load_file`, вызвала `tinyasr_session_new` для `ru`, `tinyasr_session_push` и `tinyasr_session_finish`:
  - `tinyasr_version=10`;
  - языки модели: `["en", "ru", "uk"]`, `chunk_ms=320`;
  - загрузка, создание сессии, push и finish завершились без ошибок.
- Модели Hugging Face `TelegramMessenger/TinyASR` проверены по фактическим размерам и SHA-256:
  - `en-ru-uk.tzf.gz`: 33 400 935 байт, SHA-256 `5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53`;
  - `en-ru-uk.tzf`: 38 257 705 байт, SHA-256 `78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69`, сигнатура `TZF` (`54 5a 46`);
  - `silero_vad.onnx.gz`: 1 936 861 байт, SHA-256 `4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13`;
  - `silero_vad.onnx`: 2 204 103 байта, SHA-256 `f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31`.
- Упаковка модели: `scripts/download-models.sh` (строки 16–26, 91–126) и `scripts/download-models.ps1` (строки 20–37, 127–171) скачивают архивы, проверяют размеры/SHA-256 gzip и распакованных файлов, целостность gzip, сигнатуру TZF и кладут результаты в `Vendor/Models/`. Оба скрипта **фактически запускались** на Windows с локальным кэшем upstream-архивов и завершились с кодом 0; распакованные SHA-256 совпали с закреплёнными. В CI модели кладутся в `.app/Models/`, проверяются в собранном `.app` (`scripts/build-ios.sh:148-149`) и в IPA (`:239-240`), поэтому приложение работает без сети.
- `project.yml` включает `Vendor/Models` как folder resource, поэтому модели попадают в бандл как `Models/en-ru-uk.tzf` и `Models/silero_vad.onnx`.
- При интеграции исправлена реальная ошибка: upstream не содержит `Cargo.lock`, а первоначальная версия `scripts/build-ios.sh` пыталась включить его в `git archive` (это падало бы с `fatal: pathspec 'Cargo.lock' did not match any files`). Теперь архивируются только реально существующие `src include Cargo.toml LICENSE README.md` (`scripts/build-ios.sh:272`), а `scripts/verify.py` проверяет отсутствие `Cargo.lock` в этой команде.

## Запрещённые технологии: как исключены и проверены

- В `App/` и `Config/` отсутствуют `Speech.framework`, `import Speech`, `SFSpeechRecognizer`, `SFSpeechAudioBufferRecognitionRequest`, `SFSpeechURLRecognitionRequest`, `NSSpeechRecognitionUsageDescription`, `URLSession`, `NWConnection`, `http://`, `https://`, `AVAudioFile`, `AVAudioRecorder`, `ShareLink`, `UIActivityViewController`, запись файлов и расширения аудиофайлов. Это проверяется `scripts/verify.py` (блок `FORBIDDEN_PATTERNS`, строки 67–85 карточки проверки) и подтверждено результатом 125 проверок.
- В `App/Audio/` и `App/Model/` нет истории, архива, списка записей, экспорта, шаринга и файлового ввода-вывода; аудио живёт только в `PCMBuffer` в оперативной памяти.
- В `project.yml` и workflow нет `Speech` и внешних зависимостей; сборка дополнительно проверяет `otool -L` на `Speech.framework` и строки `SFSpeech` в бинарнике (`scripts/build-ios.sh:218-224`).
- Частичный/предварительный текст в `UIPasteboard.general.string` не записывается: присваивание есть только после финального `engine.finish()` в `completeWithFinalText` (`DictationViewModel.swift:272`; это проверяет `scripts/verify.py`).

## Проверки, выполненные локально (Windows, без macOS/Xcode)

1. `python scripts/verify.py` — **125 успешных проверок, 0 предупреждений, 0 ошибок, РЕЗУЛЬТАТ OK** (код 0). Проверены обязательные файлы, `AppIntent`/`AppShortcutsProvider`, вызовы TinyASR, финальный `finish()` → `UIPasteboard.general.string`, `Info.plist`, `project.yml`, workflow, `.gitignore`, закреплённые SHA-256/размеры, заголовок и лицензии, запрещённые технологии, а также строки ключевых компонентов.
2. `powershell -ExecutionPolicy Bypass -File .\scripts\verify.ps1` — код 0, те же 125 проверок.
3. `python -m py_compile scripts/verify.py` — успешно; `bash -n` для `build-ios.sh`, `download-models.sh`, `verify.sh` — успешно; синтаксис трёх `.ps1` через PowerShell Parser — 0 ошибок; `project.yml` и workflow разобраны PyYAML — успешно.
4. Upstream TinyASR: локальная сборка `cargo build --release --features c-api` и загрузка реальной модели/сессии через C API — успешно (см. выше). `git archive` с реальными путями upstream проверен локально.
5. Упаковка моделей: `scripts/download-models.sh` и `scripts/download-models.ps1` фактически распаковали файлы и сверили SHA-256; сгенерирован `Vendor/Notices/Model-SHA256.txt`.
6. Проверено, что старый `mobile_transcribe` не изменялся (54 файла, время последнего изменения осталось 28.12.2026 16:40:06, до наших записей в новый каталог).

## Что не проверено локально и почему

- **Компиляция iOS-приложения, `xcodebuild`, App Shortcuts metadata extraction, упаковка IPA и запуск на iPhone не выполнялись**: среда — Windows без macOS, Xcode и iOS SDK. Эти шаги реально выполняются в `.github/workflows/build-ios.yml` на `macos-15`; workflow и скрипт сборки подготовлены, но **не запускались**, так как задача запрещает публикацию/push/создание удалённых репозиториев и не использует учётные данные. Первый запуск — через `scripts/setup-windows.ps1` в публичном репозитории пользователя.
- Возможные мелкие замечания компилятора SwiftUI/AppIntents на конкретной версии Xcode (например, инициализатор `AppShortcut` с `shortTitle` или извлечение метаданных App Intents) не проверены локально; в CI добавлены жёсткие проверки, которые должны выявить проблемы и вывести диагностику (`scripts/build-ios.sh:161-225`).
- Работа микрофона, реальное качество русского распознавания, App Shortcut на Action Button, копирование в буфер и офлайн-режим требуют проверки на физическом iPhone по чек-листу в `docs/WINDOWS.md` (разделы 7–10).

## Ограничения

- Требуется iOS 17.0+ (для `AVAudioApplication.requestRecordPermission`), `arm64`, только iPhone.
- AppIntent с `openAppWhenRun = true` открывает приложение; запись стартует после активации сцены, а не в фоне до открытия. Автоматического возврата в чужое приложение и автовставки нет — текст копируется в `UIPasteboard.general.string`, вставляется вручную.
- Фоновая запись не заявлена: при уходе в фон запись останавливается и запускает финальный проход; при системном прерывании — тоже останавливается и финализируется. Если iOS успеет приостановить приложение до завершения фоновой финализации, итог может не скопироваться; для надёжности не уходите из приложения до появления статуса «Готово».
- Язык распознавания один за сессию (`ru`, `uk` или `en`), выбирается до записи; автоопределение языка не используется.
- In-memory буфер ограничен 300 секундами для отображения таймера/хранения; аудио при этом потоково передаётся в TinyASR. Истории и сохранения аудио нет по замыслу.
- Модели не коммитятся в git (скачиваются при сборке, ~36 МБ gzip); для CI нужен доступ к Hugging Face. IPA **unsigned**; бесплатная подпись Apple ID — 7 дней.
- Для бесплатных macOS-минут GitHub Actions репозиторий должен быть публичным; проект и модели распространяются под GPL-3.0-or-later, соответствующий исходный код прилагается к IPA в CI.

## Шаги для Windows

Подробная инструкция — `docs/WINDOWS.md`. Кратко:

1. Установить Git for Windows, GitHub CLI, Python 3; для установки — Sideloadly/AltStore.
2. Проверить: `powershell -ExecutionPolicy Bypass -File .\scripts\verify.ps1`.
3. Создать публичный репозиторий и запушить: `powershell -ExecutionPolicy Bypass -File .\scripts\setup-windows.ps1` (спрашивает имя и подтверждение `YES`).
4. GitHub → Actions → **Build iOS IPA** → **Run workflow**; скачать артефакт `MobileTranscribeAction-iOS`.
5. Подписать/установить `MobileTranscribeAction.ipa` через Sideloadly своим Apple ID (бесплатная подпись 7 дней, включить Developer Mode/доверить профиль).
6. Один раз открыть «Диктовку», разрешить микрофон. В «Командах» добавить действие «Начать диктовку»; назначить шорткат на Action Button (Настройки → Кнопка действия → Команда). Fallback: «Открыть URL» → `multitranscribe://dictate`.
7. Нажать кнопку, произнести фразу, нажать «Остановить и распознать», дождаться «Готово»/«Скопировано в буфер обмена», вручную вставить в нужное приложение. Проверить в авиарежиме.
