// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct EngineTests {
    static func main() throws {
        let buffer = PCMBuffer(maxSamples: 16000)
        buffer.append(contentsOf: Array(repeating: 0.5, count: 17000))
        precondition(buffer.duration == 1 && buffer.snapshot().count == 16000)
        buffer.clear()
        precondition(buffer.count == 0)

        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let engine = TinyASREngine(resources: root.appendingPathComponent("Vendor"))
        precondition(tinyasr_version() == 10)
        try engine.loadIfNeeded()
        for language in DictationLanguage.allCases {
            try engine.beginSession(language: language.asrCode)
            _ = engine.push(Array(repeating: 0, count: 16000))
            precondition(engine.finish().isEmpty)
        }
        try engine.beginSession(language: "ru")
        engine.cancel()
        precondition(engine.finish().isEmpty)

        let data = try Data(contentsOf: root.appendingPathComponent(".build/speech.pcm"))
        let samples = data.withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).map { Float($0) / 32768 }
        }
        try engine.beginSession(language: "en")
        for start in stride(from: 0, to: samples.count, by: 1600) {
            _ = engine.push(Array(samples[start..<min(start + 1600, samples.count)]))
        }
        let text = engine.finish()
        print("TinyASR: \(text)")
        precondition(text.lowercased().contains("hello") && text.lowercased().contains("today"))
        print("Swift tests passed")
    }
}
