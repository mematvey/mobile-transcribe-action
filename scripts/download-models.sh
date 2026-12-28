#!/usr/bin/env bash
# Скачивает модели TinyASR с Hugging Face, проверяет размеры и SHA-256
# и распаковывает их в Vendor/Models для встраивания в IPA.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

TINYASR_PIN="39021c5372df3d311c9968583c60331e03ab097b"
HF_MODELS_BASE="https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models"

MODELS_DIR="Vendor/Models"
CACHE_DIR=".build/model-cache"
NOTICES_DIR="Vendor/Notices"

EN_RU_UK_FILE="en-ru-uk.tzf"
EN_RU_UK_GZ_SIZE=33400935
EN_RU_UK_GZ_SHA256="5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"
EN_RU_UK_SIZE=38257705
EN_RU_UK_SHA256="78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"

VAD_FILE="silero_vad.onnx"
VAD_GZ_SIZE=1936861
VAD_GZ_SHA256="4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
VAD_SIZE=2204103
VAD_SHA256="f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"

log() { printf '%s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

sha256_file() {
  local path="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$path" | awk '{print $NF}'
  else
    fail "Не найдена утилита для SHA-256 (нужна shasum, sha256sum или openssl)"
  fi
}

file_size() {
  wc -c < "$1" | tr -d '[:space:]'
}

first_bytes_hex() {
  local path="$1" count="$2"
  if command -v xxd >/dev/null 2>&1; then
    xxd -p -l "$count" "$path" | tr -d '[:space:]'
  elif command -v od >/dev/null 2>&1; then
    od -An -tx1 -N "$count" "$path" | tr -d '[:space:]'
  else
    fail "Не найдена утилита xxd/od для проверки сигнатуры файла"
  fi
}

output_is_valid() {
  local path="$1" size="$2" sha="$3"
  [[ -f "$path" ]] || return 1
  [[ "$(file_size "$path")" == "$size" ]] || return 1
  [[ "$(sha256_file "$path")" == "$sha" ]] || return 1
  return 0
}

download_gz() {
  local file_name="$1" gz_size="$2" gz_sha="$3"
  local gz_path="$CACHE_DIR/${file_name}.gz"
  local url="${HF_MODELS_BASE}/${file_name}.gz"

  if [[ -f "$gz_path" ]] && [[ "$(file_size "$gz_path")" == "$gz_size" ]] && [[ "$(sha256_file "$gz_path")" == "$gz_sha" ]]; then
    log "Кэш: ${gz_path} уже скачан и проверен."
    return 0
  fi

  rm -f "$gz_path"
  log "Скачивание: ${url}"
  if ! curl -fL --retry 2 --retry-all-errors --max-time 120 "$url" -o "$gz_path" ||
     ! output_is_valid "$gz_path" "$gz_size" "$gz_sha"; then
    log "Using the model from the pinned TinyASR revision."
    curl -fL --retry 3 --retry-all-errors --max-time 120 \
      "https://raw.githubusercontent.com/dkaraush/tinyasr/${TINYASR_PIN}/models/${file_name}.gz" -o "$gz_path"
  fi

  local actual_size actual_sha
  actual_size="$(file_size "$gz_path")"
  [[ "$actual_size" == "$gz_size" ]] || fail "Размер ${file_name}.gz не совпал: ожидалось ${gz_size}, получено ${actual_size}"

  actual_sha="$(sha256_file "$gz_path")"
  [[ "$actual_sha" == "$gz_sha" ]] || fail "SHA-256 ${file_name}.gz не совпал: ожидалось ${gz_sha}, получено ${actual_sha}"

  log "Проверено gzip: ${file_name}.gz (${actual_size} байт, ${actual_sha})"
}

ensure_model() {
  local file_name="$1" gz_size="$2" gz_sha="$3" size="$4" sha="$5"
  local out_path="$MODELS_DIR/$file_name"
  local gz_path="$CACHE_DIR/${file_name}.gz"

  if output_is_valid "$out_path" "$size" "$sha"; then
    log "Модель уже распакована и проверена: ${out_path}"
  else
    download_gz "$file_name" "$gz_size" "$gz_sha"
    gzip -t "$gz_path" || fail "Файл ${file_name}.gz повреждён (gzip -t)"
    rm -f "$out_path"
    gzip -dc "$gz_path" > "$out_path"

    local actual_size actual_sha
    actual_size="$(file_size "$out_path")"
    [[ "$actual_size" == "$size" ]] || fail "Размер ${file_name} не совпал: ожидалось ${size}, получено ${actual_size}"

    actual_sha="$(sha256_file "$out_path")"
    [[ "$actual_sha" == "$sha" ]] || fail "SHA-256 ${file_name} не совпал: ожидалось ${sha}, получено ${actual_sha}"

    log "Распаковано и проверено: ${out_path} (${actual_size} байт, ${actual_sha})"
  fi

  if [[ "$file_name" == *.tzf ]]; then
    local magic
    magic="$(first_bytes_hex "$out_path" 3)"
    [[ "$magic" == "545a46" ]] || fail "Файл ${file_name} не начинается с сигнатуры TZF (получено: ${magic})"
  else
    [[ -s "$out_path" ]] || fail "Файл ${file_name} пустой"
  fi
}

mkdir -p "$MODELS_DIR" "$CACHE_DIR" "$NOTICES_DIR"

ensure_model "$EN_RU_UK_FILE" "$EN_RU_UK_GZ_SIZE" "$EN_RU_UK_GZ_SHA256" "$EN_RU_UK_SIZE" "$EN_RU_UK_SHA256"
ensure_model "$VAD_FILE" "$VAD_GZ_SIZE" "$VAD_GZ_SHA256" "$VAD_SIZE" "$VAD_SHA256"

EN_RU_UK_ACTUAL_SIZE="$(file_size "$MODELS_DIR/$EN_RU_UK_FILE")"
EN_RU_UK_ACTUAL_SHA256="$(sha256_file "$MODELS_DIR/$EN_RU_UK_FILE")"
VAD_ACTUAL_SIZE="$(file_size "$MODELS_DIR/$VAD_FILE")"
VAD_ACTUAL_SHA256="$(sha256_file "$MODELS_DIR/$VAD_FILE")"

cat > "$NOTICES_DIR/Model-SHA256.txt" <<EOF
Модели TinyASR — фактические размеры и SHA-256
==============================================

TinyASR upstream: https://github.com/dkaraush/tinyasr
Закреплённый commit: ${TINYASR_PIN}
API version: 10
Источники моделей (Hugging Face, TelegramMessenger/TinyASR):
  ${HF_MODELS_BASE}/${EN_RU_UK_FILE}.gz
    gzip: ${EN_RU_UK_GZ_SIZE} байт
      SHA-256: ${EN_RU_UK_GZ_SHA256}
  ${HF_MODELS_BASE}/${VAD_FILE}.gz
    gzip: ${VAD_GZ_SIZE} байт
      SHA-256: ${VAD_GZ_SHA256}

Распакованные файлы в Vendor/Models/ и в бандле приложения (Models/):
  ${EN_RU_UK_FILE}: ${EN_RU_UK_ACTUAL_SIZE} байт
    SHA-256: ${EN_RU_UK_ACTUAL_SHA256}
  ${VAD_FILE}: ${VAD_ACTUAL_SIZE} байт
    SHA-256: ${VAD_ACTUAL_SHA256}

Файл сгенерирован scripts/download-models.sh при сборке.
EOF

log "Готово. Уведомление о хешах: ${NOTICES_DIR}/Model-SHA256.txt"
