#!/usr/bin/env bash
set -euo pipefail
upstream="$1"
cargo build --manifest-path "$upstream/Cargo.toml" --release --lib --features c-api
swiftc -swift-version 5 -import-objc-header Vendor/include/tinyasr.h \
  App/Audio/PCMBuffer.swift App/Shared/DictationLanguage.swift \
  App/TinyASR/TinyASREngine.swift tests/EngineTests.swift \
  -L "$upstream/target/release" -ltinyasr -liconv -framework Security \
  -o .build/engine-tests
# Use a synthetic voice so no personal recording is needed.
say -v Samantha -r 150 -o .build/speech.aiff "Hello, how are you today? I am doing very well."
afconvert -f WAVE -d LEI16@16000 -c 1 .build/speech.aiff .build/speech.wav
python3 - <<'PY'
import wave
with wave.open(".build/speech.wav") as audio:
    assert (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) == (1, 2, 16000)
    with open(".build/speech.pcm", "wb") as stream:
        stream.write(audio.readframes(audio.getnframes()))
PY
.build/engine-tests
