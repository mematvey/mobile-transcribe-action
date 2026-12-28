// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Потокобезопасный in-memory буфер PCM-сэмплов mono Float32 16 кГц.
/// Аудио хранится только в оперативной памяти и никуда не записывается.
final class PCMBuffer {
    static let sampleRate: Double = 16000

    private let lock = NSLock()
    private var samples: [Float] = []
    private let maxSamples: Int

    init(maxSamples: Int = 16000 * 300) {
        self.maxSamples = max(1024, maxSamples)
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return samples.count
    }

    /// Длительность накопленного аудио в секундах.
    var duration: Double {
        Double(count) / Self.sampleRate
    }

    /// Добавляет сэмплы; при достижении предела лишние сэмплы отбрасываются.
    func append(contentsOf newSamples: [Float]) {
        guard !newSamples.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let free = maxSamples - samples.count
        guard free > 0 else { return }
        if newSamples.count <= free {
            samples.append(contentsOf: newSamples)
        } else {
            samples.append(contentsOf: newSamples.prefix(free))
        }
    }

    func snapshot() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        samples.removeAll(keepingCapacity: false)
    }
}
