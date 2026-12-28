// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import AVFoundation

enum AudioCaptureError: LocalizedError {
    case noInput
    case converterUnavailable
    case engineStartFailed(String)

    var errorDescription: String? {
        switch self {
        case .noInput:
            return "Микрофон недоступен: входной аудиопоток не обнаружен."
        case .converterUnavailable:
            return "Не удалось создать преобразователь аудио к формату 16 кГц mono Float32."
        case .engineStartFailed(let message):
            return "Не удалось запустить захват микрофона: \(message)"
        }
    }
}

/// Захват аудио с микрофона и преобразование в 16 кГц mono Float32 в памяти.
/// Аудио не сохраняется в файлы: сэмплы передаются вызывающему через `onSamples`.
final class AudioCaptureController {
    /// Вызывается с аудиопотока: сэмплы 16 кГц mono Float32 и уровень RMS 0...1.
    var onSamples: (([Float], Float) -> Void)?
    /// Вызывается на главном потоке при системном прерывании аудиосессии.
    var onInterruption: (() -> Void)?

    private var engine: AVAudioEngine?
    private var tapInstalled = false
    private var sessionActive = false
    private var interruptionObserver: NSObjectProtocol?

    func start() throws {
        guard engine == nil else { return }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        sessionActive = true

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            deactivateSession()
            throw AudioCaptureError.noInput
        }
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ),
        let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            deactivateSession()
            throw AudioCaptureError.converterUnavailable
        }
        converter.primeMethod = .none

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            guard let pcm = Self.convert(buffer, using: converter, to: outputFormat), !pcm.isEmpty else { return }
            let sumSquares = pcm.reduce(0.0) { $0 + Double($1 * $1) }
            let rms = (sumSquares / Double(pcm.count)).squareRoot()
            let level = Float(min(1.0, rms * 9.0))
            self.onSamples?(pcm, level)
        }
        tapInstalled = true

        engine.prepare()
        do {
            try engine.start()
        } catch {
            if tapInstalled {
                input.removeTap(onBus: 0)
                tapInstalled = false
            }
            engine.stop()
            deactivateSession()
            throw AudioCaptureError.engineStartFailed(error.localizedDescription)
        }
        self.engine = engine

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            let type = AVAudioSession.InterruptionType(rawValue: rawType)
            guard type == .began else { return }
            DispatchQueue.main.async {
                self?.onInterruption?()
            }
        }
    }

    /// Идемпотентная остановка: снимает observer и tap, останавливает движок и деактивирует сессию.
    func stop() {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }
        if let engine = engine {
            if tapInstalled {
                engine.inputNode.removeTap(onBus: 0)
                tapInstalled = false
            }
            engine.stop()
            self.engine = nil
        }
        deactivateSession()
    }

    deinit {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let engine = engine {
            if tapInstalled {
                engine.inputNode.removeTap(onBus: 0)
            }
            engine.stop()
        }
    }

    private func deactivateSession() {
        guard sessionActive else { return }
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func convert(
        _ buffer: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        to outputFormat: AVAudioFormat
    ) -> [Float]? {
        let sampleRate = buffer.format.sampleRate
        guard sampleRate > 0 else { return nil }
        let estimated = Double(buffer.frameLength) * 16000.0 / sampleRate
        let capacity = AVAudioFrameCount(max(1024, Int(ceil(estimated)) + 1024))
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }

        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if !supplied {
                supplied = true
                inputStatus.pointee = .haveData
                return buffer
            }
            inputStatus.pointee = .noDataNow
            return nil
        }
        if status == .error { return nil }
        guard let channel = output.floatChannelData?[0], output.frameLength > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
