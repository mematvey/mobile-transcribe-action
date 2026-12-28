"""Check the downloadable IPA independently of the Xcode build directory."""
import hashlib
import plistlib
import sys
import zipfile

from verify import EN_RU_UK_SHA256, VAD_SHA256

BASE = "Payload/MobileTranscribeAction.app/"


def check_ipa(path):
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(set(names)) != len(names) or any(
            not name.startswith("Payload/") or ".." in name.split("/") or "\\" in name
            for name in names
        ):
            raise ValueError("Invalid archive paths")
        if archive.testzip() is not None:
            raise ValueError("Corrupt archive")
        info = plistlib.loads(archive.read(BASE + "Info.plist"))
        if (info["CFBundleExecutable"] != "MobileTranscribeAction"
                or info["CFBundleIdentifier"] != "com.personal.MobileTranscribeAction"
                or not info.get("NSMicrophoneUsageDescription")
                or "NSSpeechRecognitionUsageDescription" in info
                or "NSAppTransportSecurity" in info):
            raise ValueError("Unexpected app identity or permissions")
        executable = archive.read(BASE + info["CFBundleExecutable"])
        if executable[:8] != bytes.fromhex("cffaedfe0c000001"):
            raise ValueError("Expected arm64 Mach-O")
        if b"Speech.framework" in executable or b"SFSpeech" in executable:
            raise ValueError("Unexpected Speech framework")
        if not any("Metadata.appintents/" in name or name.endswith(".actionsdata") for name in names):
            raise ValueError("Missing App Intents metadata")
        for name, digest in (("en-ru-uk.tzf", EN_RU_UK_SHA256), ("silero_vad.onnx", VAD_SHA256)):
            if hashlib.sha256(archive.read(BASE + "Models/" + name)).hexdigest() != digest:
                raise ValueError("Model hash mismatch: " + name)


if __name__ == "__main__":
    check_ipa(sys.argv[1])
    print("IPA verified:", sys.argv[1])
