#!/usr/bin/env bash
# Сборка unsigned IPA MobileTranscribeAction на macOS / GitHub Actions (macos-15).
# Скрипт ничего не публикует и не использует секреты/подписи.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="MobileTranscribeAction"
PIN="39021c5372df3d311c9968583c60331e03ab097b"
UPSTREAM_URL="https://github.com/dkaraush/tinyasr.git"
UPSTREAM_DIR=".build/upstream-tinyasr"
IOS_DEPLOYMENT_TARGET="17.0"

HEADER_SHA256="56637eb7785bbe79e38f97dc445ff47773f4f24ae1aa18bf379d1aec177962d5"

EN_RU_UK_FILE="en-ru-uk.tzf"
EN_RU_UK_SIZE=38257705
EN_RU_UK_SHA256="78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"

VAD_FILE="silero_vad.onnx"
VAD_SIZE=2204103
VAD_SHA256="f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"

log() { printf '%s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

for tool in git curl cargo rustup xcodegen xcodebuild; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    fail "Не найдена обязательная утилита: ${tool}. Сборка iOS возможна только на macOS с Xcode и Rust."
  fi
done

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

check_file_size_sha() {
  local path="$1" expected_size="$2" expected_sha="$3"
  [[ -f "$path" ]] || fail "Файл отсутствует: $path"
  local actual_size actual_sha
  actual_size="$(file_size "$path")"
  [[ "$actual_size" == "$expected_size" ]] || fail "Размер $path не совпал: ожидалось $expected_size, получено $actual_size"
  actual_sha="$(sha256_file "$path")"
  [[ "$actual_sha" == "$expected_sha" ]] || fail "SHA-256 $path не совпал: ожидалось $expected_sha, получено $actual_sha"
}

mkdir -p Vendor/include Vendor/lib Vendor/Models Vendor/Notices dist .build
trap 'rm -rf "$ROOT_DIR/dist/Payload" "$ROOT_DIR/dist/source"' EXIT

rm -rf dist/Payload dist/source
rm -f "dist/${APP_NAME}.ipa" "dist/${APP_NAME}-CorrespondingSource.zip" dist/build.log

# --- 1. Rust target ---
if ! rustup target list --installed | grep -qx "aarch64-apple-ios"; then
  log "Добавляю Rust target aarch64-apple-ios..."
  rustup target add aarch64-apple-ios
fi

# --- 2. Upstream TinyASR (pinned commit) ---
log "Подготовка upstream TinyASR (commit ${PIN})..."
if [[ -d "$UPSTREAM_DIR/.git" ]]; then
  git -C "$UPSTREAM_DIR" remote set-url origin "$UPSTREAM_URL" >/dev/null 2>&1 || true
else
  rm -rf "$UPSTREAM_DIR"
  mkdir -p "$(dirname "$UPSTREAM_DIR")"
  git clone --filter=blob:none --no-checkout "$UPSTREAM_URL" "$UPSTREAM_DIR"
fi
git -C "$UPSTREAM_DIR" sparse-checkout init --cone
git -C "$UPSTREAM_DIR" sparse-checkout set src include
git -C "$UPSTREAM_DIR" fetch --depth 1 origin "$PIN"
git -C "$UPSTREAM_DIR" checkout --detach "$PIN"
ACTUAL_PIN="$(git -C "$UPSTREAM_DIR" rev-parse HEAD)"
[[ "$ACTUAL_PIN" == "$PIN" ]] || fail "Commit upstream не совпал: ожидался ${PIN}, получен ${ACTUAL_PIN}"

UPSTREAM_HEADER="$UPSTREAM_DIR/include/tinyasr.h"
[[ -f "$UPSTREAM_HEADER" ]] || fail "В upstream отсутствует include/tinyasr.h"
if [[ -f "Vendor/include/tinyasr.h" ]]; then
  cmp -s "Vendor/include/tinyasr.h" "$UPSTREAM_HEADER" || fail "Vendor/include/tinyasr.h отличается от include/tinyasr.h закреплённого commit ${PIN}"
fi
cp "$UPSTREAM_HEADER" "Vendor/include/tinyasr.h"
HEADER_ACTUAL_SHA="$(sha256_file "Vendor/include/tinyasr.h")"
[[ "$HEADER_ACTUAL_SHA" == "$HEADER_SHA256" ]] || fail "SHA-256 заголовка tinyasr.h не совпал: ожидалось ${HEADER_SHA256}, получено ${HEADER_ACTUAL_SHA}"

[[ -f "$UPSTREAM_DIR/LICENSE" ]] || fail "В upstream отсутствует LICENSE"
cp "$UPSTREAM_DIR/LICENSE" "Vendor/Notices/TinyASR-LICENSE.txt"

# --- 3. Модели ---
log "Скачивание и проверка моделей..."
bash scripts/download-models.sh

# Run the same Swift wrapper against the native library on the macOS runner.
if [[ "${CI:-}" == "true" ]]; then
  bash tests/run-swift.sh "$UPSTREAM_DIR"
fi

# --- 4. Сборка libtinyasr.a для iOS arm64 ---
log "Сборка libtinyasr.a (aarch64-apple-ios, feature c-api)..."
(
  cd "$UPSTREAM_DIR"
  IPHONEOS_DEPLOYMENT_TARGET="$IOS_DEPLOYMENT_TARGET" cargo rustc --release \
    --target aarch64-apple-ios --features c-api -- --print native-static-libs
) 2>&1 | tee dist/rust-native-libs.log

LIB_SRC="$UPSTREAM_DIR/target/aarch64-apple-ios/release/libtinyasr.a"
[[ -f "$LIB_SRC" ]] || fail "cargo не создал ${LIB_SRC}"
cp "$LIB_SRC" "Vendor/lib/libtinyasr.a"
LIB_INFO="$(lipo -info "Vendor/lib/libtinyasr.a" 2>&1 || true)"
log "lipo -info: ${LIB_INFO}"
printf '%s\n' "$LIB_INFO" | grep -q 'arm64' || fail "libtinyasr.a не содержит архитектуру arm64 (${LIB_INFO})"

# --- 5. XcodeGen и xcodebuild ---
log "Генерация Xcode-проекта..."
xcodegen generate --spec project.yml

log "Сборка приложения (unsigned, iphoneos, arm64)..."
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  build 2>&1 | tee dist/build.log

# --- 6. Проверки собранного .app ---
APP="build/Build/Products/Release-iphoneos/${APP_NAME}.app"
[[ -d "$APP" ]] || fail "Собранный бандл не найден: ${APP}"
EXEC="$APP/$APP_NAME"
[[ -f "$EXEC" ]] || fail "Не найден исполняемый файл приложения: ${EXEC}"

EXEC_FILE_INFO="$(file "$EXEC")"
log "file: ${EXEC_FILE_INFO}"
printf '%s\n' "$EXEC_FILE_INFO" | grep -qi 'arm64' || fail "Исполняемый файл приложения не ARM64: ${EXEC_FILE_INFO}"

check_file_size_sha "$APP/Models/$EN_RU_UK_FILE" "$EN_RU_UK_SIZE" "$EN_RU_UK_SHA256"
check_file_size_sha "$APP/Models/$VAD_FILE" "$VAD_SIZE" "$VAD_SHA256"

PLIST="$APP/Info.plist"
[[ -f "$PLIST" ]] || fail "В бандле отсутствует Info.plist: ${PLIST}"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST" 2>/dev/null || true)"
[[ "$BUNDLE_ID" == "com.personal.MobileTranscribeAction" ]] || fail "Неожиданный CFBundleIdentifier: ${BUNDLE_ID}"
MIC_DESC="$(/usr/libexec/PlistBuddy -c 'Print :NSMicrophoneUsageDescription' "$PLIST" 2>/dev/null || true)"
[[ -n "$MIC_DESC" ]] || fail "NSMicrophoneUsageDescription отсутствует или пуст в Info.plist"
if /usr/libexec/PlistBuddy -c 'Print :NSSpeechRecognitionUsageDescription' "$PLIST" >/dev/null 2>&1; then
  fail "NSSpeechRecognitionUsageDescription не должен присутствовать в Info.plist"
fi

# Метаданные App Intents (ExtractAppIntentsMetadata).
INTENT_PATHS="$(find "$APP" \( -iname 'Metadata.appintents' -o -iname '*.actionsdata' \) -print 2>/dev/null || true)"
if [[ -z "$INTENT_PATHS" ]]; then
  log "Диагностика бандла (поиск метаданных App Intents):"
  find "$APP" -maxdepth 4 \( -iname '*appintents*' -o -iname '*.actionsdata' -o -iname '*intent*' \) -print >&2 2>/dev/null || true
  fail "В бандле не найдены метаданные App Intents (Metadata.appintents или *.actionsdata)"
fi

metadata_is_nonempty() {
  local path="$1"
  if [[ -f "$path" ]]; then
    [[ -s "$path" ]]
  elif [[ -d "$path" ]]; then
    find "$path" -type f -size +0c -print -quit 2>/dev/null | grep -q .
  else
    return 1
  fi
}

METADATA_NONEMPTY=0
while IFS= read -r intent_path; do
  [[ -n "$intent_path" ]] || continue
  if metadata_is_nonempty "$intent_path"; then
    METADATA_NONEMPTY=1
    log "App Intents metadata: ${intent_path}"
  fi
done <<< "$INTENT_PATHS"
[[ "$METADATA_NONEMPTY" == "1" ]] || fail "Метаданные App Intents найдены, но пусты: ${INTENT_PATHS}"

bundle_contains_token() {
  local token="$1"
  if LC_ALL=C grep -aqF "$token" "$EXEC" 2>/dev/null; then
    return 0
  fi
  while IFS= read -r intent_path; do
    [[ -n "$intent_path" ]] || continue
    if [[ -f "$intent_path" ]]; then
      if LC_ALL=C grep -aqF "$token" "$intent_path" 2>/dev/null; then
        return 0
      fi
    elif [[ -d "$intent_path" ]]; then
      if LC_ALL=C grep -aqFr "$token" "$intent_path" 2>/dev/null; then
        return 0
      fi
    fi
  done <<< "$INTENT_PATHS"
  if nm "$EXEC" 2>/dev/null | LC_ALL=C grep -qF "$token"; then
    return 0
  fi
  return 1
}

for token in StartDictationIntent DictationShortcuts TinyASR; do
  bundle_contains_token "$token" || fail "В бинарнике и метаданных App Intents не найдено следов '${token}'"
  log "Найден след в бинарнике/метаданных: ${token}"
done

OTOOL_LIBS="$(otool -L "$EXEC")"
if printf '%s\n' "$OTOOL_LIBS" | grep -q 'Speech.framework'; then
  fail "Исполняемый файл слинкован с Speech.framework (запрещённая технология)"
fi
if LC_ALL=C grep -aqF 'SFSpeech' "$EXEC" 2>/dev/null; then
  fail "В исполняемом файле найдена строка SFSpeech (запрещённая технология)"
fi
log "Проверено: Speech.framework / SFSpeech отсутствуют."

# --- 7. Упаковка unsigned IPA ---
IPA="dist/${APP_NAME}.ipa"
rm -rf dist/Payload
mkdir -p dist/Payload
ditto "$APP" "dist/Payload/${APP_NAME}.app"
(
  cd dist
  /usr/bin/zip -qry "${APP_NAME}.ipa" Payload
)
rm -rf dist/Payload
unzip -tq "$IPA" || fail "Проверка целостности IPA не прошла: ${IPA}"
IPA_LIST="$(unzip -l "$IPA")"
printf '%s\n' "$IPA_LIST" | grep -Fq "Payload/${APP_NAME}.app/Models/${EN_RU_UK_FILE}" || fail "В IPA нет Models/${EN_RU_UK_FILE}"
printf '%s\n' "$IPA_LIST" | grep -Fq "Payload/${APP_NAME}.app/Models/${VAD_FILE}" || fail "В IPA нет Models/${VAD_FILE}"
log "IPA готов: ${IPA} ($(file_size "$IPA") байт)"

# --- 8. Corresponding source (GPL-3.0-or-later) ---
SRC_DIR="dist/source"
SRC_ZIP="dist/${APP_NAME}-CorrespondingSource.zip"
mkdir -p "$SRC_DIR"

copy_if_exists() {
  local item="$1"
  if [[ -e "$item" ]]; then
    mkdir -p "$SRC_DIR/$(dirname "$item")"
    cp -R "$item" "$SRC_DIR/$item"
  else
    log "Предупреждение: ${item} отсутствует и не попадёт в corresponding source."
  fi
}

for item in App Config docs scripts tests project.yml README.md REPORT.md LICENSE .gitignore .github; do
  copy_if_exists "$item"
done
mkdir -p "$SRC_DIR/Vendor"
for item in Vendor/Notices Vendor/Models Vendor/include; do
  copy_if_exists "$item"
done

check_file_size_sha "$SRC_DIR/Vendor/Models/$EN_RU_UK_FILE" "$EN_RU_UK_SIZE" "$EN_RU_UK_SHA256"
check_file_size_sha "$SRC_DIR/Vendor/Models/$VAD_FILE" "$VAD_SIZE" "$VAD_SHA256"

log "Архивирование исходников upstream (commit ${PIN})..."
mkdir -p "$SRC_DIR/upstream"
# В upstream нет Cargo.lock (зависимостей нет), поэтому архивируем только реально существующие пути.
git -C "$UPSTREAM_DIR" archive "$PIN" src include Cargo.toml LICENSE README.md | tar -x -C "$SRC_DIR/upstream"

(
  cd "$SRC_DIR"
  /usr/bin/zip -qry "../${APP_NAME}-CorrespondingSource.zip" .
)
rm -rf "$SRC_DIR"
unzip -tq "$SRC_ZIP" || fail "Проверка целостности corresponding source zip не прошла: ${SRC_ZIP}"

SRC_LIST="$(unzip -l "$SRC_ZIP")"
printf '%s\n' "$SRC_LIST" | grep -Fq "App/MobileTranscribeActionApp.swift" || fail "В corresponding source нет App/MobileTranscribeActionApp.swift"
printf '%s\n' "$SRC_LIST" | grep -Fq "upstream/src/" || fail "В corresponding source нет исходников upstream/src"
printf '%s\n' "$SRC_LIST" | grep -Fq "Models/${EN_RU_UK_FILE}" || fail "В corresponding source нет Models/${EN_RU_UK_FILE}"
printf '%s\n' "$SRC_LIST" | grep -Fq "Models/${VAD_FILE}" || fail "В corresponding source нет Models/${VAD_FILE}"
log "Corresponding source готов: ${SRC_ZIP} ($(file_size "$SRC_ZIP") байт)"

log "Сборка завершена успешно."
