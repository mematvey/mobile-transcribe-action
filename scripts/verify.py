#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Кроссплатформенная статическая проверка проекта MobileTranscribeAction.

Запускается на Windows и в GitHub Actions (macOS). Сетевые вызовы не выполняет.
Возвращает код 0 при успехе и 1 при ошибках.
"""

import hashlib
import plistlib
import re
import sys
from pathlib import Path

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

ROOT = Path(__file__).resolve().parent.parent

PIN = "39021c5372df3d311c9968583c60331e03ab097b"
HEADER_SHA256 = "56637eb7785bbe79e38f97dc445ff47773f4f24ae1aa18bf379d1aec177962d5"

EN_RU_UK_GZ_SIZE = 33400935
EN_RU_UK_GZ_SHA256 = "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"
EN_RU_UK_SIZE = 38257705
EN_RU_UK_SHA256 = "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"

VAD_GZ_SIZE = 1936861
VAD_GZ_SHA256 = "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
VAD_SIZE = 2204103
VAD_SHA256 = "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"

REQUIRED_FILES = [
    "App/MobileTranscribeActionApp.swift",
    "App/DictationView.swift",
    "App/Shared/DictationLanguage.swift",
    "App/TinyASR/TinyASREngine.swift",
    "App/Intents/DictationLaunchCenter.swift",
    "App/Intents/DictationIntents.swift",
    "App/Audio/PCMBuffer.swift",
    "App/Audio/AudioCaptureController.swift",
    "App/Model/DictationViewModel.swift",
    "Config/Info.plist",
    "Vendor/include/tinyasr.h",
    "Vendor/Notices/TinyASR-LICENSE.txt",
    "Vendor/Notices/Sources.txt",
    "project.yml",
    ".github/workflows/build-ios.yml",
    "scripts/build-ios.sh",
    "scripts/download-models.sh",
    "scripts/download-models.ps1",
    "scripts/verify.py",
    "scripts/verify.ps1",
    "scripts/verify.sh",
    "scripts/setup-windows.ps1",
    ".gitignore",
    "docs/BUILD.md",
    "docs/WINDOWS.md",
    "docs/TINYASR.md",
    "README.md",
    "REPORT.md",
    "LICENSE",
]

FORBIDDEN_PATTERNS = [
    ("Speech.framework", r"Speech\.framework"),
    ("import Speech", r"\bimport\s+Speech\b"),
    ("SFSpeechRecognizer", r"\bSFSpeechRecognizer\b"),
    ("SFSpeechAudioBufferRecognitionRequest", r"\bSFSpeechAudioBufferRecognitionRequest\b"),
    ("SFSpeechURLRecognitionRequest", r"\bSFSpeechURLRecognitionRequest\b"),
    ("URLSession", r"\bURLSession\b"),
    ("NWConnection", r"\bNWConnection\b"),
    ("http://", r"http://"),
    ("https://", r"https://"),
    ("AVAudioFile", r"\bAVAudioFile\b"),
    ("AVAudioRecorder", r"\bAVAudioRecorder\b"),
    ("ShareLink", r"\bShareLink\b"),
    ("UIActivityViewController", r"\bUIActivityViewController\b"),
    ("FileManager.default.createFile", r"FileManager\.default\.createFile"),
    ("Data(contentsOf:)", r"\bData\s*\(\s*contentsOf\s*:"),
    (".write(to:)", r"\.write\s*\(\s*to\s*:"),
    (".m4a/.wav/.mp3", r"\.(?:m4a|wav|mp3)\b"),
]

errors = []
warnings = []
ok_count = 0
report_lines = []


def ok(message):
    global ok_count
    ok_count += 1
    print("[OK] " + message)


def fail(message):
    errors.append(message)
    print("[FAIL] " + message)


def warn(message):
    warnings.append(message)
    print("[WARN] " + message)


def check(condition, ok_message, fail_message):
    if condition:
        ok(ok_message)
        return True
    fail(fail_message)
    return False


def rel(path):
    try:
        return path.relative_to(ROOT).as_posix()
    except ValueError:
        return path.as_posix()


def read_text(rel_path):
    path = ROOT / rel_path
    try:
        return path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        return path.read_text(encoding="utf-8", errors="replace")


def file_sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def line_at_offset(text, offset):
    return text.count("\n", 0, offset) + 1


def line_number(text, pattern, flags=0):
    match = re.search(pattern, text, flags)
    if not match:
        return None
    return line_at_offset(text, match.start())


def check_required_files():
    missing = []
    empty = []
    for rel_path in REQUIRED_FILES:
        path = ROOT / rel_path
        if not path.is_file():
            missing.append(rel_path)
        elif path.stat().st_size == 0:
            empty.append(rel_path)
    for rel_path in missing:
        fail("Отсутствует обязательный файл: " + rel_path)
    for rel_path in empty:
        fail("Обязательный файл пуст: " + rel_path)
    if not missing and not empty:
        ok("Обязательные файлы на месте: %d" % len(REQUIRED_FILES))

    for rel_path in ("Vendor/Models", "Vendor/Models/.gitkeep", "Vendor/lib", "Vendor/lib/.gitkeep"):
        exists = (ROOT / rel_path).exists()
        check(exists, "Есть путь для XcodeGen: " + rel_path, "Отсутствует путь для XcodeGen: " + rel_path)


def check_language():
    rel_path = "App/Shared/DictationLanguage.swift"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)
    check(re.search(r"\benum\s+DictationLanguage\b", text) is not None,
          rel_path + ": enum DictationLanguage объявлен",
          rel_path + ": не найден enum DictationLanguage")
    check(("String" in text and "CaseIterable" in text and "Identifiable" in text),
          rel_path + ": String, CaseIterable, Identifiable",
          rel_path + ": у DictationLanguage нет String/CaseIterable/Identifiable")
    for case in ("ru", "uk", "en"):
        found = re.search(r"\bcase\s+" + case + r"\b", text) is not None
        check(found, rel_path + ": язык " + case, rel_path + ": нет языка " + case)
    check(re.search(r"\bvar\s+asrCode\s*:\s*String\b", text) is not None,
          rel_path + ": asrCode: String",
          rel_path + ": нет свойства asrCode: String")


def check_intents():
    rel_path = "App/Intents/DictationIntents.swift"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)

    check(re.search(r"\bstruct\s+StartDictationIntent\s*:\s*AppIntent\b", text) is not None,
          rel_path + ": StartDictationIntent: AppIntent",
          rel_path + ": нет struct StartDictationIntent: AppIntent")
    open_ok = re.search(r"openAppWhenRun[\s\S]{0,160}?\btrue\b", text) is not None
    check(open_ok,
          rel_path + ": openAppWhenRun = true",
          rel_path + ": openAppWhenRun отсутствует или не равен true")
    check(re.search(r"\bstruct\s+DictationShortcuts\s*:\s*AppShortcutsProvider\b", text) is not None,
          rel_path + ": DictationShortcuts: AppShortcutsProvider",
          rel_path + ": нет struct DictationShortcuts: AppShortcutsProvider")
    check(re.search(r"\bAppShortcut\s*\(", text) is not None,
          rel_path + ": AppShortcut",
          rel_path + ": нет AppShortcut")
    check("DictationLaunchCenter.shared.requestStart()" in text,
          rel_path + ": perform() ставит запрос старта диктовки",
          rel_path + ": perform() не вызывает DictationLaunchCenter.shared.requestStart()")
    app_name_literal = "\\(.applicationName)"
    check(app_name_literal in text,
          rel_path + ": \\(.applicationName)",
          rel_path + ": нет \\(.applicationName) в фразах")

    for label, pattern in (
        ("StartDictationIntent", r"\bStartDictationIntent\b"),
        ("openAppWhenRun", r"\bopenAppWhenRun\b"),
        ("DictationShortcuts", r"\bDictationShortcuts\b"),
        ("AppShortcut(", r"\bAppShortcut\s*\("),
        ("\\(.applicationName)", re.escape(app_name_literal)),
    ):
        line = line_number(text, pattern)
        if line is not None:
            report_lines.append((rel_path, line, label))


def enclosing_function(lines, line_no):
    """Имя ближайшей функции выше строки line_no (1-based) или None."""
    pattern = re.compile(
        r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*"
        r"(?:private\s+|fileprivate\s+|internal\s+|public\s+|open\s+|final\s+|static\s+|class\s+|override\s+)*"
        r"func\s+(\w+)"
    )
    for index in range(min(line_no - 1, len(lines)) - 1, -1, -1):
        match = pattern.match(lines[index])
        if match:
            return match.group(1)
    return None


def check_view_model():
    rel_path = "App/Model/DictationViewModel.swift"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)
    lines = text.splitlines()

    finish_matches = list(re.finditer(r"\bengine\.finish\s*\(", text))
    paste_matches = list(re.finditer(r"UIPasteboard\.general\.string\s*=", text))

    check(bool(finish_matches),
          rel_path + ": вызов engine.finish()",
          rel_path + ": не найден вызов engine.finish()")
    check(bool(paste_matches),
          rel_path + ": присваивание UIPasteboard.general.string =",
          rel_path + ": не найдено присваивание UIPasteboard.general.string =")

    if finish_matches:
        finish_line = line_at_offset(text, finish_matches[0].start())
        report_lines.append((rel_path, finish_line, "engine.finish()"))

    # Финальный текст из finish() должен передаваться в completeWithFinalText,
    # а UIPasteboard.general.string должен присваиваться именно внутри этой функции.
    finish_assignment = re.search(r"let\s+(\w+)\s*=\s*(?:self\.)?engine\.finish\s*\(\s*\)", text)
    if finish_assignment:
        result_var = finish_assignment.group(1)
        check(re.search(r"completeWithFinalText\s*\(\s*" + re.escape(result_var) + r"\s*\)", text) is not None,
              rel_path + ": результат engine.finish() передаётся в completeWithFinalText(...)",
              rel_path + ": результат engine.finish() не передаётся в completeWithFinalText(...)")
        call_match = re.search(r"completeWithFinalText\s*\(\s*" + re.escape(result_var) + r"\s*\)", text)
        if call_match:
            report_lines.append((rel_path, line_at_offset(text, call_match.start()), "completeWithFinalText(finalText)"))
    else:
        fail(rel_path + ": не найдено присваивание результата engine.finish() локальной переменной")

    complete_def = re.search(r"func\s+completeWithFinalText\s*\([^)]*\)\s*\{", text)
    final_paste_match = None
    if complete_def:
        body_start = complete_def.end()
        next_def = re.search(r"\n\s{4}(?:private\s+|fileprivate\s+|internal\s+)?func\s+\w+\s*\(", text[body_start:])
        body_end = body_start + next_def.start() if next_def else len(text)
        body = text[body_start:body_end]
        final_paste_match = re.search(r"UIPasteboard\.general\.string\s*=", body)
        check(final_paste_match is not None,
              rel_path + ": completeWithFinalText присваивает UIPasteboard.general.string",
              rel_path + ": в completeWithFinalText нет присваивания UIPasteboard.general.string")
        if final_paste_match:
            absolute_offset = body_start + final_paste_match.start()
            report_lines.append((rel_path, line_at_offset(text, absolute_offset), "UIPasteboard.general.string = (после finish)"))
    else:
        fail(rel_path + ": не найдена функция completeWithFinalText")

    ordered = final_paste_match is not None and finish_matches
    check(ordered,
          rel_path + ": копирование в буфер идёт после финального finish()",
          rel_path + ": не удалось подтвердить, что UIPasteboard.general.string присваивается после engine.finish()")


def check_engine():
    rel_path = "App/TinyASR/TinyASREngine.swift"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)

    for function in (
        "tinyasr_load_file",
        "tinyasr_set_threads",
        "tinyasr_session_new",
        "tinyasr_session_push",
        "tinyasr_session_finish",
        "tinyasr_session_free",
        "tinyasr_free",
    ):
        pattern = r"\b" + function + r"\s*\("
        found = re.search(pattern, text) is not None
        check(found,
              rel_path + ": вызов " + function,
              rel_path + ": нет вызова " + function)
        line = line_number(text, pattern)
        if line is not None:
            report_lines.append((rel_path, line, function))

    for filename in ("en-ru-uk.tzf", "silero_vad.onnx"):
        found = filename in text
        check(found,
              rel_path + ": имя файла " + filename,
              rel_path + ": нет имени файла " + filename)
        line = line_number(text, re.escape(filename))
        if line is not None:
            report_lines.append((rel_path, line, filename))


def check_info_plist():
    rel_path = "Config/Info.plist"
    path = ROOT / rel_path
    if not path.is_file():
        return
    try:
        with path.open("rb") as handle:
            data = plistlib.load(handle)
    except Exception as exc:
        fail(rel_path + ": не удалось разобрать Info.plist: %s" % exc)
        return

    check(isinstance(data, dict), rel_path + ": корректный plist-словарь", rel_path + ": корень plist не словарь")
    if not isinstance(data, dict):
        return

    mic = data.get("NSMicrophoneUsageDescription")
    check(isinstance(mic, str) and len(mic.strip()) > 0,
          rel_path + ": NSMicrophoneUsageDescription заполнен",
          rel_path + ": NSMicrophoneUsageDescription отсутствует или пуст")

    check("NSSpeechRecognitionUsageDescription" not in data,
          rel_path + ": NSSpeechRecognitionUsageDescription отсутствует",
          rel_path + ": присутствует запрещённый ключ NSSpeechRecognitionUsageDescription")

    schemes = []
    url_types = data.get("CFBundleURLTypes", [])
    if isinstance(url_types, list):
        for item in url_types:
            if isinstance(item, dict):
                item_schemes = item.get("CFBundleURLSchemes", [])
                if isinstance(item_schemes, list):
                    schemes.extend(str(scheme) for scheme in item_schemes)
    check("multitranscribe" in schemes,
          rel_path + ": URL-схема multitranscribe (fallback multitranscribe://dictate)",
          rel_path + ": нет URL-схемы multitranscribe")

    raw = read_text(rel_path)
    mic_line = line_number(raw, r"<key>NSMicrophoneUsageDescription</key>")
    if mic_line is not None:
        report_lines.append((rel_path, mic_line, "NSMicrophoneUsageDescription"))
    scheme_line = line_number(raw, r"<string>multitranscribe</string>")
    if scheme_line is not None:
        report_lines.append((rel_path, scheme_line, "URL scheme multitranscribe"))

    fallback_found = False
    fallback_line = None
    app_dir = ROOT / "App"
    if app_dir.is_dir():
        for swift_path in sorted(app_dir.rglob("*.swift")):
            content = swift_path.read_text(encoding="utf-8", errors="replace")
            if "dictate" in content.lower():
                fallback_found = True
                fallback_line = line_number(content, r"dictate", re.IGNORECASE)
                if fallback_line is not None:
                    report_lines.append((rel(swift_path), fallback_line, "fallback host /dictate"))
                break
    if fallback_found:
        ok("Fallback multitranscribe://dictate (host dictate) найден в App/")
    else:
        warn("В App/ не найден обработчик host 'dictate' для fallback multitranscribe://dictate")


def strip_swift_comments(text):
    """Удаляет // и /* */ комментарии Swift, сохраняя строковые литералы и переводы строк."""
    out = []
    i = 0
    n = len(text)
    while i < n:
        char = text[i]
        if char == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        if char == "/" and i + 1 < n and text[i + 1] == "*":
            depth = 1
            out.append("  ")
            i += 2
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                else:
                    out.append("\n" if text[i] == "\n" else " ")
                    i += 1
            continue
        if text.startswith('"""', i):
            out.append('"""')
            i += 3
            while i < n:
                if text.startswith('"""', i):
                    out.append('"""')
                    i += 3
                    break
                if text[i] == "\\" and i + 1 < n:
                    out.append(text[i:i + 2])
                    i += 2
                    continue
                out.append(text[i])
                i += 1
            continue
        if char == '"':
            out.append(char)
            i += 1
            while i < n:
                current = text[i]
                out.append(current)
                i += 1
                if current == "\\" and i < n:
                    out.append(text[i])
                    i += 1
                    continue
                if current == '"' or current == "\n":
                    break
            continue
        out.append(char)
        i += 1
    return "".join(out)


def find_forbidden_hits(cleaned_text, original_text):
    hits = []
    original_lines = original_text.splitlines()
    for label, pattern in FORBIDDEN_PATTERNS:
        for match in re.finditer(pattern, cleaned_text):
            line = line_at_offset(cleaned_text, match.start())
            snippet = ""
            if 0 < line <= len(original_lines):
                snippet = original_lines[line - 1].strip()
            hits.append((line, "%s -> %s" % (label, snippet[:160])))
    return hits


def collect_plist_strings(path):
    raw = path.read_bytes()
    try:
        data = plistlib.loads(raw)
    except Exception:
        text = raw.decode("utf-8", errors="replace")
        text = re.sub(r"<!DOCTYPE[^>]*>", "", text)
        text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
        return [text]
    values = []

    def walk(obj):
        if isinstance(obj, dict):
            for value in obj.values():
                walk(value)
        elif isinstance(obj, list):
            for value in obj:
                walk(value)
        elif isinstance(obj, str):
            values.append(obj)

    walk(data)
    return values


def check_forbidden():
    app_dir = ROOT / "App"
    config_dir = ROOT / "Config"
    app_files = sorted(app_dir.rglob("*.swift")) if app_dir.is_dir() else []
    config_files = sorted(path for path in config_dir.rglob("*") if path.is_file()) if config_dir.is_dir() else []

    if not app_files and not config_files:
        fail("Не найдены файлы App/ и Config/ для проверки запрещённых технологий")
        return

    total_hits = 0
    for path in app_files:
        rel_path = rel(path)
        original = path.read_text(encoding="utf-8", errors="replace")
        cleaned = strip_swift_comments(original)
        for line, description in find_forbidden_hits(cleaned, original):
            total_hits += 1
            fail("Запрещённый паттерн в %s:%d: %s" % (rel_path, line, description))

    for path in config_files:
        rel_path = rel(path)
        if path.suffix.lower() == ".plist":
            values = collect_plist_strings(path)
            for value in values:
                for label, pattern in FORBIDDEN_PATTERNS:
                    if re.search(pattern, value):
                        total_hits += 1
                        fail("Запрещённый паттерн в %s (значение plist): %s" % (rel_path, label))
        else:
            original = path.read_text(encoding="utf-8", errors="replace")
            cleaned = re.sub(r"<!DOCTYPE[^>]*>", "", original)
            cleaned = re.sub(r"<!--.*?-->", "", cleaned, flags=re.S)
            for line, description in find_forbidden_hits(cleaned, original):
                total_hits += 1
                fail("Запрещённый паттерн в %s:%d: %s" % (rel_path, line, description))

    if total_hits == 0:
        ok("Запрещённые технологии не найдены в App/ (%d файлов) и Config/ (%d файлов)" % (len(app_files), len(config_files)))


def has_folder_source(text, folder):
    path_first = re.search(
        r"path:\s*[\"']?" + re.escape(folder) + r"[\"']?\s*\n\s*type:\s*folder\b",
        text,
    )
    type_first = re.search(
        r"type:\s*folder\b\s*\n\s*path:\s*[\"']?" + re.escape(folder) + r"[\"']?",
        text,
    )
    return path_first is not None or type_first is not None


def check_project_yml():
    rel_path = "project.yml"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)
    regex_rules = [
        ("name: MobileTranscribeAction", r"(?m)^name:\s*MobileTranscribeAction\s*$"),
        ("deploymentTarget iOS 17.0", r"iOS:\s*[\"']?17\.0[\"']?"),
        ("SWIFT_VERSION 5.0", r"SWIFT_VERSION:\s*[\"']?5\.0[\"']?"),
        ("CODE_SIGN_STYLE: Automatic", r"CODE_SIGN_STYLE:\s*Automatic\b"),
        ("ENABLE_USER_SCRIPT_SANDBOXING: NO", r"ENABLE_USER_SCRIPT_SANDBOXING:\s*NO\b"),
        ("PRODUCT_BUNDLE_IDENTIFIER", r"PRODUCT_BUNDLE_IDENTIFIER:\s*com\.personal\.MobileTranscribeAction\b"),
        ("PRODUCT_NAME", r"PRODUCT_NAME:\s*MobileTranscribeAction\b"),
        ("INFOPLIST_FILE: Config/Info.plist", r"INFOPLIST_FILE:\s*Config/Info\.plist\b"),
        ("GENERATE_INFOPLIST_FILE: NO", r"GENERATE_INFOPLIST_FILE:\s*NO\b"),
        ("SWIFT_OBJC_BRIDGING_HEADER", r"SWIFT_OBJC_BRIDGING_HEADER:\s*Vendor/include/tinyasr\.h\b"),
        ("TARGETED_DEVICE_FAMILY 1", r"TARGETED_DEVICE_FAMILY:\s*[\"']?1[\"']?\s*$"),
        ("MARKETING_VERSION 1.0", r"MARKETING_VERSION:\s*[\"']?1\.0[\"']?"),
        ("CURRENT_PROJECT_VERSION 1", r"CURRENT_PROJECT_VERSION:\s*[\"']?1[\"']?"),
    ]
    for label, pattern in regex_rules:
        found = re.search(pattern, text, re.M) is not None
        check(found, "project.yml: " + label, "project.yml: отсутствует " + label)

    substr_rules = [
        ("HEADER_SEARCH_PATHS $(SRCROOT)/Vendor/include", "HEADER_SEARCH_PATHS", "$(SRCROOT)/Vendor/include"),
        ("LIBRARY_SEARCH_PATHS $(SRCROOT)/Vendor/lib", "LIBRARY_SEARCH_PATHS", "$(SRCROOT)/Vendor/lib"),
        ("OTHER_LDFLAGS -ltinyasr", "OTHER_LDFLAGS", "-ltinyasr"),
        ("OTHER_LDFLAGS -liconv", "OTHER_LDFLAGS", "-liconv"),
        ("OTHER_LDFLAGS Security", "OTHER_LDFLAGS", "-framework Security"),
        ("OTHER_LDFLAGS CoreFoundation", "OTHER_LDFLAGS", "-framework CoreFoundation"),
        ("OTHER_LDFLAGS Foundation", "OTHER_LDFLAGS", "-framework Foundation"),
    ]
    for label, key, value in substr_rules:
        found = (key in text) and (value in text)
        check(found, "project.yml: " + label, "project.yml: нет " + label)

    check(has_folder_source(text, "Vendor/Models"),
          "project.yml: Vendor/Models как folder resource",
          "project.yml: Vendor/Models не подключён как type: folder")
    check(has_folder_source(text, "Vendor/Notices"),
          "project.yml: Vendor/Notices как folder resource",
          "project.yml: Vendor/Notices не подключён как type: folder")
    check("Speech" not in text,
          "project.yml: Speech отсутствует",
          "project.yml: найдено упоминание Speech")
    check(("packages:" not in text) and ("YouTubeKit" not in text),
          "project.yml: нет внешних пакетов/зависимостей",
          "project.yml: обнаружены внешние пакеты/зависимости")


def check_workflow():
    rel_path = ".github/workflows/build-ios.yml"
    if not (ROOT / rel_path).is_file():
        return
    text = read_text(rel_path)
    rules = [
        ("runs-on: macos-15", r"runs-on:\s*macos-15\b"),
        ("workflow_dispatch", r"\bworkflow_dispatch\b"),
        ("push в main", r"push:\s*\n\s*branches:\s*\[\s*main\s*\]"),
        ("permissions", r"permissions:"),
        ("contents: read", r"contents:\s*read\b"),
        ("pinned checkout", r"actions/checkout@[a-f0-9]{40}\b"),
        ("pinned upload", r"actions/upload-artifact@[a-f0-9]{40}\b"),
        ("dist/MobileTranscribeAction.ipa", r"dist/MobileTranscribeAction\.ipa"),
        ("dist/MobileTranscribeAction-CorrespondingSource.zip", r"dist/MobileTranscribeAction-CorrespondingSource\.zip"),
        ("scripts/build-ios.sh", r"scripts/build-ios\.sh"),
        ("if-no-files-found: error", r"if-no-files-found:\s*error"),
        ("retention-days: 14", r"retention-days:\s*14\b"),
        ("always() для лога", r"if:\s*always\(\)"),
        ("dist/build.log", r"dist/build\.log"),
    ]
    for label, pattern in rules:
        found = re.search(pattern, text, re.M) is not None
        check(found, rel_path + ": " + label, rel_path + ": отсутствует " + label)

    no_secrets = re.search(r"\bsecrets\.", text) is None and "${{ secrets" not in text.lower()
    check(no_secrets,
          rel_path + ": секреты не используются",
          rel_path + ": обнаружено использование secrets")
    check("Speech" not in text,
          rel_path + ": Speech отсутствует",
          rel_path + ": найдено упоминание Speech")


def check_gitignore():
    rel_path = ".gitignore"
    if not (ROOT / rel_path).is_file():
        return
    lines = [line.strip() for line in read_text(rel_path).splitlines()]
    required_lines = [
        "Vendor/Models/*",
        "!Vendor/Models/.gitkeep",
        "Vendor/lib/*",
        "!Vendor/lib/.gitkeep",
        ".build/",
        "upstream/",
        "build/",
        "dist/",
        "*.xcodeproj",
        "DerivedData/",
        ".DS_Store",
        "*.ipa",
        "*.xcuserstate",
        "xcuserdata/",
        "Vendor/Notices/Model-SHA256.txt",
    ]
    for entry in required_lines:
        check(entry in lines,
              ".gitignore: " + entry,
              ".gitignore: отсутствует правило " + entry)

    ignores_github = any(
        line in (".github", ".github/", ".github/*", "*", "**")
        for line in lines
        if line and not line.startswith("#") and not line.startswith("!")
    )
    check(not ignores_github,
          ".gitignore: .github не игнорируется",
          ".gitignore: .github/workflows может быть проигнорирован")


def check_model_constants():
    download_scripts = ["scripts/download-models.sh", "scripts/download-models.ps1"]
    hashes = [
        ("en-ru-uk.tzf.gz", EN_RU_UK_GZ_SHA256),
        ("en-ru-uk.tzf", EN_RU_UK_SHA256),
        ("silero_vad.onnx.gz", VAD_GZ_SHA256),
        ("silero_vad.onnx", VAD_SHA256),
    ]
    sizes = [
        ("en-ru-uk.tzf.gz", str(EN_RU_UK_GZ_SIZE)),
        ("en-ru-uk.tzf", str(EN_RU_UK_SIZE)),
        ("silero_vad.onnx.gz", str(VAD_GZ_SIZE)),
        ("silero_vad.onnx", str(VAD_SIZE)),
    ]
    for rel_path in download_scripts:
        if not (ROOT / rel_path).is_file():
            continue
        low = read_text(rel_path).lower()
        for label, expected in hashes:
            found = expected.lower() in low
            check(found,
                  "%s: SHA-256 %s совпадает с закреплённым" % (rel_path, label),
                  "%s: нет закреплённого SHA-256 для %s" % (rel_path, label))
        for label, expected in sizes:
            found = expected in low
            check(found,
                  "%s: размер %s = %s" % (rel_path, label, expected),
                  "%s: нет закреплённого размера для %s (%s)" % (rel_path, label, expected))

    build_script = "scripts/build-ios.sh"
    if (ROOT / build_script).is_file():
        low = read_text(build_script).lower()
        for label, expected in (
            ("en-ru-uk.tzf", EN_RU_UK_SHA256),
            ("silero_vad.onnx", VAD_SHA256),
        ):
            found = expected.lower() in low
            check(found,
                  "%s: SHA-256 %s совпадает с закреплённым" % (build_script, label),
                  "%s: нет закреплённого SHA-256 для %s" % (build_script, label))
        check(PIN in read_text(build_script),
              build_script + ": commit upstream закреплён",
              build_script + ": не найден закреплённый commit " + PIN)
        build_text = read_text(build_script)
        archive_line = ""
        for line in build_text.splitlines():
            if "git -C" in line and "archive" in line:
                archive_line = line
                break
        check("Cargo.lock" not in archive_line,
              build_script + ": git archive не запрашивает отсутствующий в upstream Cargo.lock",
              build_script + ": git archive запрашивает Cargo.lock, которого нет в upstream")
        check(re.search(r"git\s+-C\s+\"\$UPSTREAM_DIR\"\s+archive\s+\"\$PIN\"\s+src\s+include\s+Cargo\.toml\s+LICENSE\s+README\.md", build_text) is not None,
              build_script + ": git archive содержит реальные пути upstream",
              build_script + ": git archive не содержит ожидаемый набор путей upstream")


def check_header_and_license():
    header_path = "Vendor/include/tinyasr.h"
    if (ROOT / header_path).is_file():
        text = read_text(header_path)
        for function in (
            "tinyasr_version",
            "tinyasr_load_file",
            "tinyasr_set_threads",
            "tinyasr_session_new",
            "tinyasr_session_push",
            "tinyasr_session_finish",
            "tinyasr_session_free",
            "tinyasr_free",
        ):
            found = re.search(r"\b" + function + r"\s*\(", text) is not None
            check(found,
                  header_path + ": объявлена " + function,
                  header_path + ": не найдена " + function)
        actual_sha = file_sha256(ROOT / header_path)
        check(actual_sha == HEADER_SHA256,
              header_path + ": SHA-256 совпадает с закреплённым заголовком",
              header_path + ": SHA-256 не совпадает (ожидалось %s, получено %s)" % (HEADER_SHA256, actual_sha))

    license_path = "Vendor/Notices/TinyASR-LICENSE.txt"
    if (ROOT / license_path).is_file():
        text = read_text(license_path)
        check(len(text.strip()) > 1000 and ("GNU" in text) and ("GPL" in text or "General Public License" in text),
              license_path + ": текст GNU GPL присутствует",
              license_path + ": файл пуст или не содержит GNU GPL")

    root_license = "LICENSE"
    if (ROOT / root_license).is_file():
        text = read_text(root_license)
        check(len(text.strip()) > 1000 and ("GNU" in text) and ("GPL" in text or "General Public License" in text),
              root_license + ": текст GNU GPL присутствует",
              root_license + ": файл пуст или не содержит GNU GPL")


def print_report():
    if report_lines:
        print("\n--- Ключевые компоненты (файл:строка) ---")
        for rel_path, line, label in report_lines:
            print("%s:%s: %s" % (rel_path, line, label))


def main():
    print("=== MobileTranscribeAction: статическая проверка ===")
    print("Корень проекта: %s" % ROOT)
    check_required_files()
    check_language()
    check_intents()
    check_view_model()
    check_engine()
    check_info_plist()
    check_forbidden()
    check_project_yml()
    check_workflow()
    check_gitignore()
    check_model_constants()
    check_header_and_license()
    print_report()

    print("\n=== Итог ===")
    print("Успешных проверок: %d" % ok_count)
    print("Предупреждений: %d" % len(warnings))
    for message in warnings:
        print("  [WARN] " + message)
    if errors:
        print("Ошибок: %d" % len(errors))
        for message in errors:
            print("  [FAIL] " + message)
        print("РЕЗУЛЬТАТ: FAIL")
        return 1
    print("РЕЗУЛЬТАТ: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
