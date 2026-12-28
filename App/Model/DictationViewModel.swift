// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import AVFoundation
import UIKit
import Combine
import SwiftUI

/// Модель экрана диктовки: запись с микрофона, локальная расшифровка TinyASR,
/// копирование финального текста в общий буфер обмена.
final class DictationViewModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case recording
        case transcribing
        case finished
        case failed
    }

    @Published var language: DictationLanguage = .ru
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var liveTranscript: String = ""
    @Published private(set) var finalTranscript: String = ""
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var copiedToClipboard: Bool = false
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var level: Float = 0

    var isBusy: Bool { phase == .preparing || phase == .recording || phase == .transcribing }
    var isRecording: Bool { phase == .recording }
    var canStart: Bool { phase == .idle || phase == .finished || phase == .failed }
    var canStop: Bool { phase == .recording }

    private let launchCenter: DictationLaunchCenter
    private let engine = TinyASREngine()
    private let capture = AudioCaptureController()
    private let buffer = PCMBuffer()
    private let inferenceQueue = DispatchQueue(
        label: "com.personal.MobileTranscribeAction.tinyasr",
        qos: .userInitiated
    )
    private var token = UUID()
    private var timer: Timer?
    private var isSceneActive = false
    private var cancellables = Set<AnyCancellable>()

    init(launchCenter: DictationLaunchCenter = .shared) {
        self.launchCenter = launchCenter
        launchCenter.$requestCounter
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                guard self.isSceneActive else { return }
                if self.launchCenter.consumePendingStart(), self.canStart {
                    self.startRecording()
                }
            }
            .store(in: &cancellables)
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Scene и URL

    func handleScenePhase(_ scenePhase: ScenePhase) {
        switch scenePhase {
        case .active:
            isSceneActive = true
            if launchCenter.consumePendingStart(), canStart {
                startRecording()
            }
        case .background:
            isSceneActive = false
            if phase == .preparing {
                cancel()
            } else if phase == .recording {
                stopRecording()
            }
        case .inactive:
            isSceneActive = false
        @unknown default:
            break
        }
    }

    func handleOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == "multitranscribe",
              url.host?.lowercased() == "dictate" else { return }
        launchCenter.requestStart()
        if isSceneActive, launchCenter.consumePendingStart(), canStart {
            startRecording()
        }
    }

    // MARK: - Управление записью

    func startRecording() {
        guard canStart else { return }
        let sessionToken = UUID()
        token = sessionToken
        timer?.invalidate()
        timer = nil
        liveTranscript = ""
        finalTranscript = ""
        errorMessage = nil
        copiedToClipboard = false
        elapsedSeconds = 0
        level = 0
        buffer.clear()
        phase = .preparing
        let lang = language

        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.token == sessionToken else { return }
                guard granted else {
                    self.fail("Нет доступа к микрофону. Разрешите его в Настройках → Конфиденциальность → Микрофон.")
                    return
                }
                self.inferenceQueue.async {
                    do {
                        try self.engine.loadIfNeeded()
                        try self.engine.beginSession(language: lang.asrCode)
                        DispatchQueue.main.async {
                            guard self.token == sessionToken else {
                                self.inferenceQueue.async { self.engine.cancel() }
                                return
                            }
                            self.beginCapture(token: sessionToken)
                        }
                    } catch {
                        self.engine.cancel()
                        let message = error.localizedDescription
                        DispatchQueue.main.async {
                            guard self.token == sessionToken else { return }
                            self.fail(message)
                        }
                    }
                }
            }
        }
    }

    func stopRecording() {
        guard phase == .recording else { return }
        phase = .transcribing
        level = 0
        timer?.invalidate()
        timer = nil
        capture.onSamples = nil
        capture.onInterruption = nil
        capture.stop()
        buffer.clear()
        let stopToken = token
        inferenceQueue.async {
            let finalText = self.engine.finish()
            DispatchQueue.main.async {
                guard self.token == stopToken else { return }
                self.completeWithFinalText(finalText)
            }
        }
    }

    func cancel() {
        token = UUID()
        timer?.invalidate()
        timer = nil
        capture.onSamples = nil
        capture.onInterruption = nil
        capture.stop()
        buffer.clear()
        inferenceQueue.async { self.engine.cancel() }
        if Thread.isMainThread {
            applyIdleState()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applyIdleState()
            }
        }
    }

    func reset() {
        if isBusy {
            cancel()
        } else {
            token = UUID()
            timer?.invalidate()
            timer = nil
            capture.onSamples = nil
            capture.onInterruption = nil
            capture.stop()
            buffer.clear()
            applyIdleState()
        }
    }

    func copyFinalTextToPasteboard() {
        let trimmed = finalTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIPasteboard.general.string = finalTranscript
        copiedToClipboard = true
    }

    // MARK: - Внутренняя логика

    private func beginCapture(token captureToken: UUID) {
        capture.onSamples = { [weak self] samples, rms in
            guard let self else { return }
            self.buffer.append(contentsOf: samples)
            let duration = self.buffer.duration
            self.inferenceQueue.async {
                let text = self.engine.push(samples)
                DispatchQueue.main.async {
                    guard self.token == captureToken, self.phase == .recording else { return }
                    if let text {
                        self.liveTranscript = text
                    }
                    self.elapsedSeconds = Int(duration)
                    self.level = rms
                }
            }
        }
        capture.onInterruption = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.token == captureToken else { return }
                if self.phase == .recording {
                    self.stopRecording()
                }
            }
        }
        do {
            try capture.start()
            guard token == captureToken else {
                capture.onSamples = nil
                capture.onInterruption = nil
                capture.stop()
                inferenceQueue.async { self.engine.cancel() }
                return
            }
            phase = .recording
            startTimer(token: captureToken)
        } catch {
            capture.onSamples = nil
            capture.onInterruption = nil
            capture.stop()
            inferenceQueue.async { self.engine.cancel() }
            fail("Не удалось запустить запись: \(error.localizedDescription)")
        }
    }

    private func startTimer(token timerToken: UUID) {
        timer?.invalidate()
        let newTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, self.token == timerToken, self.phase == .recording else { return }
            self.elapsedSeconds = Int(self.buffer.duration)
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func completeWithFinalText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            liveTranscript = ""
            finalTranscript = ""
            copiedToClipboard = false
            phase = .failed
            errorMessage = "Речь не распознана. Попробуйте ещё раз или проверьте микрофон."
            return
        }
        finalTranscript = trimmed
        liveTranscript = trimmed
        UIPasteboard.general.string = trimmed
        copiedToClipboard = true
        phase = .finished
        errorMessage = nil
    }

    private func fail(_ message: String) {
        timer?.invalidate()
        timer = nil
        level = 0
        phase = .failed
        errorMessage = message
    }

    private func applyIdleState() {
        phase = .idle
        liveTranscript = ""
        finalTranscript = ""
        errorMessage = nil
        copiedToClipboard = false
        elapsedSeconds = 0
        level = 0
    }
}
