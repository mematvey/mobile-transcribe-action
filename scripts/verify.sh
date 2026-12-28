#!/usr/bin/env bash
# Запускает scripts/verify.py на macOS/Linux, пробрасывая код возврата.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if command -v python3 >/dev/null 2>&1; then
  exec python3 scripts/verify.py "$@"
elif command -v python >/dev/null 2>&1; then
  exec python scripts/verify.py "$@"
else
  echo "ОШИБКА: python3 не найден. Установите Python 3." >&2
  exit 1
fi
