import hashlib
import io
import plistlib
import sys
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import check_ipa


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.files = {
            "Info.plist": plistlib.dumps({
                "CFBundleExecutable": "MobileTranscribeAction",
                "CFBundleIdentifier": "com.personal.MobileTranscribeAction",
                "NSMicrophoneUsageDescription": "Microphone",
            }),
            "MobileTranscribeAction": bytes.fromhex("cffaedfe0c000001"),
            "Metadata.appintents/data": b"metadata",
            "Models/en-ru-uk.tzf": b"model",
            "Models/silero_vad.onnx": b"vad",
        }

    def check(self):
        stream = io.BytesIO()
        with zipfile.ZipFile(stream, "w") as archive:
            for name, data in self.files.items():
                archive.writestr(check_ipa.BASE + name, data)
        with patch.object(check_ipa, "EN_RU_UK_SHA256", hashlib.sha256(b"model").hexdigest()), \
             patch.object(check_ipa, "VAD_SHA256", hashlib.sha256(b"vad").hexdigest()):
            check_ipa.check_ipa(stream)

    def test_valid(self):
        self.check()

    def test_wrong_model(self):
        self.files["Models/en-ru-uk.tzf"] = b"invalid"
        with self.assertRaisesRegex(ValueError, "hash mismatch"):
            self.check()

    def test_path_traversal(self):
        self.files["../other"] = b"invalid"
        with self.assertRaisesRegex(ValueError, "archive paths"):
            self.check()

    def test_missing_shortcut(self):
        del self.files["Metadata.appintents/data"]
        with self.assertRaisesRegex(ValueError, "App Intents"):
            self.check()

    def test_speech_framework(self):
        self.files["MobileTranscribeAction"] += b"Speech.framework"
        with self.assertRaisesRegex(ValueError, "Speech"):
            self.check()
