// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum TinyASRError: LocalizedError {
    case missingModel(String)
    case modelLoadFailed(String)
    case sessionFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingModel(let message):
            return message
        case .modelLoadFailed(let message):
            return message
        case .sessionFailed(let message):
            return message
        }
    }
}

/// Синхронная обёртка над C API TinyASR.
/// Не потокобезопасна: все методы должны вызываться строго последовательно
/// на одной serial DispatchQueue.
final class TinyASREngine {
    static let modelPackName = "en-ru-uk"
    static let modelFileName = "en-ru-uk.tzf"
    static let vadFileName = "silero_vad.onnx"

    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private struct Event: Decodable {
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    private var model: OpaquePointer?
    private var session: OpaquePointer?
    private var committed: [Word] = []
    private var partial: [Word] = []

    private let resources: URL?

    init(resources: URL? = Bundle.main.resourceURL) {
        self.resources = resources
    }

    deinit {
        if let active = session {
            tinyasr_session_free(active)
            session = nil
        }
        if let loaded = model {
            tinyasr_free(loaded)
            model = nil
        }
    }

    /// Загружает встроенные в bundle ресурсы Models/en-ru-uk.tzf и
    /// Models/silero_vad.onnx (повторный вызов безопасен).
    func loadIfNeeded() throws {
        if model != nil { return }

        let asrPath = try resourcePath(Self.modelFileName)
        let vadPath = try resourcePath(Self.vadFileName)

        var err = [CChar](repeating: 0, count: 1024)
        let loaded = asrPath.withCString { asr in
            vadPath.withCString { vad in
                tinyasr_load_file(asr, vad, &err, err.count)
            }
        }

        guard let loaded else {
            let reason = String(cString: err)
            throw TinyASRError.modelLoadFailed(
                "Не удалось загрузить модель TinyASR: \(reason.isEmpty ? "неизвестная ошибка" : reason)"
            )
        }

        tinyasr_set_threads(loaded, 2)
        model = loaded
    }

    /// Начинает streaming-сессию TinyASR для одного языка ("ru", "uk", "en");
    /// при необходимости загружает модель.
    func beginSession(language: String) throws {
        if session != nil {
            cancel()
        }

        try loadIfNeeded()
        guard let loaded = model else {
            throw TinyASRError.missingModel("Модель TinyASR не загружена.")
        }

        var err = [CChar](repeating: 0, count: 1024)
        let created = language.withCString { lang in
            tinyasr_session_new(loaded, lang, nil, 4, 0, &err, err.count)
        }

        guard let created else {
            let reason = String(cString: err)
            throw TinyASRError.sessionFailed(
                "Не удалось начать сессию TinyASR для языка «\(language)»: \(reason.isEmpty ? "неизвестная ошибка" : reason)"
            )
        }

        session = created
        committed = []
        partial = []
    }

    /// Добавляет PCM 16 кГц mono Float32; возвращает актуальный текст
    /// (committed + partial) или nil.
    func push(_ samples: [Float]) -> String? {
        guard let active = session else { return nil }
        guard !samples.isEmpty else { return render(committed + partial) }

        let jsonPointer = samples.withUnsafeBufferPointer { buffer in
            tinyasr_session_push(active, buffer.baseAddress, buffer.count)
        }
        return applyEvents(jsonPointer)
    }

    /// Завершает сессию финальным проходом, освобождает её и возвращает итоговый текст.
    func finish() -> String {
        guard let active = session else {
            return render(committed + partial)
        }

        let result = applyEvents(tinyasr_session_finish(active))
        tinyasr_session_free(active)
        session = nil
        return result
    }

    /// Отменяет сессию без финального прохода.
    func cancel() {
        if let active = session {
            tinyasr_session_free(active)
            session = nil
        }
        committed = []
        partial = []
    }

    private func resourcePath(_ fileName: String) throws -> String {
        guard let root = resources else {
            throw TinyASRError.missingModel(
                "Не найден каталог ресурсов приложения для файла Models/\(fileName)."
            )
        }
        let url = root
            .appendingPathComponent("Models")
            .appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw TinyASRError.missingModel(
                "В приложении отсутствует встроенный файл модели: Models/\(fileName)."
            )
        }
        return url.path
    }

    private func applyEvents(_ jsonPointer: UnsafePointer<CChar>?) -> String {
        guard let jsonPointer else {
            return render(committed + partial)
        }

        let json = String(cString: jsonPointer)
        guard let data = json.data(using: .utf8),
              let events = try? JSONDecoder().decode([Event].self, from: data) else {
            return render(committed + partial)
        }

        for event in events {
            switch event.type {
            case "commit":
                committed.append(contentsOf: event.words ?? [])
                partial = []
            case "replace":
                committed = event.words ?? []
                partial = []
            case "partial":
                partial = (event.open ?? []) + (event.tail ?? [])
            default:
                break
            }
        }

        return render(committed + partial)
    }

    private func render(_ words: [Word]) -> String {
        var result = ""
        for word in words {
            if !result.isEmpty && word.join != true && !result.hasSuffix("\n") && !word.text.hasPrefix("\n") {
                result += " "
            }
            result += word.text
        }
        return result
    }
}
