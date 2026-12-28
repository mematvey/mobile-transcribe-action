# MobileTranscribeAction (iOS)

Минимальное личное iOS-приложение для диктовки: нажатие Action Button (или запуск App Shortcut / URL) открывает экран диктовки, записывает речь с микрофона, локально распознаёт её встроенным **TinyASR `en-ru-uk`** и после финального прохода копирует готовый текст в системный буфер обмена. Текст вставляется в нужное поле вручную штатной клавиатурой.

Проект является отдельной чистой реализацией в `C:/Users/memel/repos/experiments_and_ideas/mobile_transcribe_action`. Предыдущий каталог `mobile_transcribe` не изменялся.

## Что используется и чего нет

- **Есть:** Swift, SwiftUI, AVFoundation (только микрофон и преобразование в PCM 16 кГц mono Float32), App Intents (`AppIntent` + `AppShortcutsProvider`), UIKit (`UIPasteboard.general.string`), нативный Rust/C API TinyASR v10 (закреплённый upstream), встроенные в бандл модели `Models/en-ru-uk.tzf` и `Models/silero_vad.onnx`.
- **Нет:** `Speech.framework`, `SFSpeechRecognizer`, облачного/серверного fallback, сетевых запросов в приложении, записи аудио в файлы, диктофона с архивом/историей, экспорта/шеринга, клавишного расширения, автовставки в чужие поля.

## Как работает сценарий

1. Пользователь нажимает Action Button или запускает шорткат с действием **«Начать диктовку»** (`StartDictationIntent`).
2. `StartDictationIntent` с `openAppWhenRun = true` открывает приложение и через `DictationLaunchCenter` ставит запрос на старт. Запись фактически начинается после активации сцены (`scenePhase == .active`) — требование iOS для работы с микрофоном.
3. Единственный экран приложения — экран диктовки `DictationView`: выбор языка (`ru`/`uk`/`en`), индикатор записи, таймер, уровень микрофона, кнопки «Остановить и распознать» и «Отмена».
4. Аудио с микрофона преобразуется в PCM 16 кГц mono Float32 и одновременно:
   - складывается в in-memory буфер `PCMBuffer` (без записи на диск);
   - передаётся в streaming-сессию `TinyASREngine` (`tinyasr_session_push`), чтобы показывать предварительный текст.
5. После остановки вызывается финальный проход `tinyasr_session_finish`; итоговый текст передаётся в `completeWithFinalText`, где присваивается `UIPasteboard.general.string`. Предварительный/пустой текст в буфер обмена не копируется.
6. Пользователь возвращается в своё приложение и вставляет текст вручную.

Запасной вариант запуска — URL-схема `multitranscribe://dictate` (обрабатывается `DictationViewModel.handleOpenURL`). Автоматического возврата в предыдущее приложение и автоматической вставки нет — iOS не позволяет делать это без участия пользователя.

## Структура проекта

```text
mobile_transcribe_action/
├── App/
│   ├── MobileTranscribeActionApp.swift      # @main SwiftUI App
│   ├── DictationView.swift                  # единственный экран диктовки
│   ├── Shared/DictationLanguage.swift       # ru/uk/en
│   ├── Intents/
│   │   ├── DictationIntents.swift           # StartDictationIntent + AppShortcutsProvider
│   │   └── DictationLaunchCenter.swift      # передача запроса start из AppIntent/URL
│   ├── Audio/
│   │   ├── AudioCaptureController.swift     # AVAudioEngine/AVAudioConverter, без файлов
│   │   └── PCMBuffer.swift                  # in-memory буфер 16 кГц mono Float32
│   ├── Model/DictationViewModel.swift       # запись → TinyASR finish → UIPasteboard
│   └── TinyASR/TinyASREngine.swift          # Swift-обёртка над C API TinyASR v10
├── Config/Info.plist                        # микрофон, URL-схема, без Speech-разрешения
├── Vendor/
│   ├── include/tinyasr.h                    # точная копия upstream-заголовка (pin)
│   ├── lib/                                 # libtinyasr.a собирается в CI/на macOS
│   ├── Models/                              # модели скачиваются при сборке, в git не входят
│   └── Notices/                             # лицензии и источники
├── scripts/                                 # сборка, модели, verify, Windows helper
├── docs/                                    # TINYASR.md, BUILD.md, WINDOWS.md
├── project.yml                              # XcodeGen-описание проекта
├── .github/workflows/build-ios.yml          # сборка unsigned IPA в GitHub Actions
├── REPORT.md                                # подробный отчёт: пути, строки, проверки, ограничения
├── README.md
└── LICENSE                                  # GPL-3.0-or-later
```

Точные пути и номера строк ключевых компонентов, результаты всех проверок и ограничения — в [REPORT.md](REPORT.md).

## TinyASR и модель

- Upstream: <https://github.com/dkaraush/tinyasr>, commit `39021c5372df3d311c9968583c60331e03ab097b`, API version 10.
- Модель: <https://huggingface.co/TelegramMessenger/TinyASR> — `models/en-ru-uk.tzf.gz` и `models/silero_vad.onnx.gz`.
- Модели скачиваются на этапе сборки, проверяются по размеру и SHA-256, распаковываются и копируются в бандл как `Models/en-ru-uk.tzf` и `Models/silero_vad.onnx` (работа в авиарежиме).
- Закреплённые хеши и технические детали C API: [docs/TINYASR.md](docs/TINYASR.md), [Vendor/Notices/Sources.txt](Vendor/Notices/Sources.txt).
- Один язык за сессию (`ru`, `uk`, `en`); язык выбирается на экране до начала записи.
- Лицензии: TinyASR (библиотека и модели) — **GPL-3.0-or-later**; Silero VAD — MIT. При распространении IPA сохраняйте уведомления и соответствующий исходный код; CI-сборка кладёт его рядом с IPA (`MobileTranscribeAction-CorrespondingSource.zip`).

## Требования и ограничения

- iOS **17.0+**, только iPhone, ARM64. Для кнопки Action Button нужен iPhone с этой кнопкой (на остальных доступны «Команды»/«Касание сзади»).
- Сборка iOS-приложения возможна только на macOS с Xcode (локально) или в **GitHub Actions на `macos-15`**. На Windows собрать/подписать IPA средствами Apple нельзя; подпись и установка — через Sideloadly/AltStore своим Apple ID.
- Это **unsigned IPA**: бесплатная подпись Apple ID действует 7 дней, затем требуется переподпись.
- Запись идёт только в активном приложении: при уходе в фон или системном прерывании она останавливается и финализируется (фоновая аудио-мода не заявлена). Ограничение in-memory буфера для отображения таймера — 5 минут; само распознавание получает аудио потоком.
- Автовозврата в чужое приложение и автовставки нет; после копирования текста в буфер нужно вручную переключиться и вставить его.
- Первый запуск и первое нажатие требуют разрешения микрофона. После установки откройте приложение один раз, чтобы iOS зарегистрировала App Shortcuts.
- Требуется доступ к Hugging Face во время сборки (в CI) для скачивания моделей. В готовом приложении сеть не используется.
- Для бесплатных macOS-минут GitHub Actions репозиторий должен быть публичным (проект и так распространяется под GPL-3.0-or-later).

## Установка на iPhone через Xcode

[Инструкция для Mac](docs/MACOS.md) описывает установку из готового архива без дополнительных инструментов и загрузки моделей.

## Быстрый старт для пользователя Windows

Подробная инструкция с пояснениями — [docs/WINDOWS.md](docs/WINDOWS.md). Кратко:

1. Установите Git for Windows, GitHub CLI (`gh`), Python 3 и Sideloadly (или AltStore).
2. Проверьте проект локально из корня:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\verify.ps1
   ```
3. Создайте новый публичный репозиторий и отправьте проект (скрипт интерактивный, спрашивает подтверждение `YES`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\setup-windows.ps1
   ```
4. В GitHub → **Actions** → **Build iOS IPA** → **Run workflow** дождитесь сборки и скачайте артефакт `MobileTranscribeAction-iOS`. Внутри — `MobileTranscribeAction.ipa` и `MobileTranscribeAction-CorrespondingSource.zip`.
5. Подпишите и установите `MobileTranscribeAction.ipa` через Sideloadly своим Apple ID; при запросе включите режим разработчика и доверьте профиль.
6. Откройте «Диктовку» один раз и разрешите микрофон.
7. В приложении **«Команды»** добавьте действие «Диктовка» → **«Начать диктовку»** в шорткат. Назначьте этот шорткат на Action Button: Настройки → **Кнопка действия** → **Команда** → выберите шорткат.
   - Запасной вариант: шорткат с действием **«Открыть URL»** → `multitranscribe://dictate`.
8. Нажмите Action Button → приложение откроется на экране диктовки и начнёт запись → произнесите фразу → **«Остановить и распознать»** → итоговый текст автоматически окажется в буфере обмена → вернитесь в нужное приложение и вставьте вручную.
9. Проверка офлайн: включите **Авиарежим**, повторите диктовку русской фразы и убедитесь, что текст с пунктуацией/заглавными появился и скопирован.

Для локальной подготовки/проверки моделей на Windows (необязательно, для CI не нужно):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\download-models.ps1
```

## Сборка на macOS / в GitHub Actions

- Workflow: `.github/workflows/build-ios.yml` (запуск вручную или по push в `main`).
- Локально на macOS: `bash scripts/build-ios.sh` — собирает `libtinyasr.a` для `aarch64-apple-ios`, генерирует Xcode-проект через XcodeGen, собирает unsigned `.app`, проверяет модели/App Intents/отсутствие Speech и упаковывает IPA + corresponding source.
- Подробности, требования и типичные ошибки — [docs/BUILD.md](docs/BUILD.md).

## Проверки

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify.ps1   # Windows
```
```bash
bash scripts/verify.sh                                          # macOS/Linux
```

`scripts/verify.py` проверяет наличие всех компонентов, реальные вызовы TinyASR, `AppIntent`/`AppShortcutsProvider`, `UIPasteboard.general.string` после финального `engine.finish()`, `Info.plist`, `project.yml`, workflow, `.gitignore`, закреплённые SHA-256 моделей и заголовка и отсутствие запрещённых технологий. Проверки в CI-сборке дополнительно контролируют содержимое собранного `.app` и IPA (модели, метаданные App Intents, архитектуру, отсутствие `Speech.framework`).
