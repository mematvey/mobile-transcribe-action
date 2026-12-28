# TinyASR в проекте

## Закреплённая версия

- Upstream: https://github.com/dkaraush/tinyasr
- Commit: `39021c5372df3d311c9968583c60331e03ab097b`
- Версия API: `tinyasr_version() == 10` (один язык на сессию распознавания).
- Заголовок: `Vendor/include/tinyasr.h` — точная копия `include/tinyasr.h` из закреплённого commit.
  SHA-256: `56637eb7785bbe79e38f97dc445ff47773f4f24ae1aa18bf379d1aec177962d5`.
- Лицензия: GPL-3.0-or-later. Текст: `Vendor/Notices/TinyASR-LICENSE.txt`.
- Источники и лицензии: `Vendor/Notices/Sources.txt`.

## Используемые C-функции

Сигнатуры из `tinyasr.h` (C-функции доступны через bridging header, Swift-модуль не импортируется):

```c
tinyasr_models *tinyasr_load_file(const char *asr_path, const char *vad_path,
                                  char *err, size_t err_len);
void tinyasr_set_threads(tinyasr_models *m, uint32_t threads);

tinyasr_session *tinyasr_session_new(const tinyasr_models *m, const char *lang,
                                     double (*clock)(void), uint32_t beam,
                                     int low_cpu, char *err, size_t err_len);
const char *tinyasr_session_push(tinyasr_session *s, const float *pcm, size_t n);
const char *tinyasr_session_finish(tinyasr_session *s);
void tinyasr_session_free(tinyasr_session *s);
void tinyasr_free(tinyasr_models *m);
```

Дополнительно заголовок объявляет `tinyasr_chunk_ms`, `tinyasr_lang_count` и
`tinyasr_lang`; обёртка на них не завязана, но они доступны для проверок.

## Аудио и языки

- PCM: mono, Float32, 16 кГц, значения в диапазоне `[-1, 1]`.
- Один язык на сессию: `en`, `ru` или `uk` для пакета `en-ru-uk`.
- Язык передаётся в `tinyasr_session_new`; при смене языка создаётся новая сессия.
- `beam = 4`, `low_cpu = 0`, `clock = nil`, `threads = 2` (как в обёртке).
- После `tinyasr_session_push` / `tinyasr_session_finish` возвращается UTF-8 JSON-массив событий:
  - `commit` — `words` добавляются к committed, partial очищается;
  - `replace` — committed заменяется на `words`, partial очищается;
  - `partial` — partial = `open + tail`;
  - `eou` и неизвестные типы игнорируются.
- Строки, возвращаемые C API, валидны до следующего вызова объекта; Swift-обёртка копирует их сразу.
- Ошибки загрузки/создания сессии возвращаются через буфер `err`; обёртка преобразует их в `TinyASRError`.

## Модели и файлы

Расположение в bundle: `Bundle.main.resourceURL/Models/`.

| Файл | Размер (байт) | SHA-256 |
|---|---:|---|
| `Models/en-ru-uk.tzf.gz` (источник) | 33 400 935 | `5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53` |
| `Models/en-ru-uk.tzf` (распакованный) | 38 257 705 | `78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69` |
| `Models/silero_vad.onnx.gz` (источник) | 1 936 861 | `4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13` |
| `Models/silero_vad.onnx` (распакованный) | 2 204 103 | `f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31` |

- `en-ru-uk.tzf` начинается с сигнатуры `T Z F 3 ...`.
- URL источников: https://huggingface.co/TelegramMessenger/TinyASR/tree/main/models
  (файлы `resolve/main/models/en-ru-uk.tzf.gz` и `resolve/main/models/silero_vad.onnx.gz`).

## Лицензии

- TinyASR (библиотека и модели): GNU GPL v3.0 or later.
- Silero VAD: MIT (https://github.com/snakers4/silero-vad).
- Модели распространяются в составе IPA; при распространении соблюдать GPL-3.0-or-later
  и поставлять соответствующий исходный код.

## Ограничения

- Только локальный offline-инференс: сетевые вызовы не используются.
- Не используется `Speech.framework` / `SFSpeechRecognizer`.
- Не используется `tinypar`: `tinyasr_set_para` / `tinyasr_set_para_file` не вызываются.
- Обёртка синхронная, без async и без `@MainActor`; все вызовы должны выполняться
  строго последовательно на одной serial `DispatchQueue`.
- Обёртка не записывает файлы, не воспроизводит аудио и не работает с буфером обмена.
- Ресурсы читаются только из `Bundle.main.resourceURL/Models/`.
