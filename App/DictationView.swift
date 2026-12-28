// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UIKit
import Foundation

/// Единственный экран приложения: локальная диктовка через TinyASR `en-ru-uk`.
/// Аудио остаётся в памяти, финальный текст после распознавания копируется в UIPasteboard.
struct DictationView: View {
    @StateObject private var model = DictationViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    languagePicker
                    statusCard
                    transcriptSection
                    privacyNote
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Диктовка")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            model.handleScenePhase(scenePhase)
        }
        .onChange(of: scenePhase) { _, newPhase in
            model.handleScenePhase(newPhase)
        }
        .onOpenURL { url in
            model.handleOpenURL(url)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text("TinyASR · en-ru-uk")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text("Голос в текст без сети")
                .font(.title2.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var languagePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Язык распознавания")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            Picker("Язык распознавания", selection: $model.language) {
                ForEach(DictationLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)
            Text("TinyASR распознаёт один выбранный язык за сессию.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(statusTitle)
                    .font(.headline)
                Spacer()
                if model.phase == .recording || model.elapsedSeconds > 0 {
                    Text(formattedTime)
                        .font(.system(.headline, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(model.isRecording ? Color.red : Color.accentColor)
                        .frame(width: max(4, proxy.size.width * CGFloat(levelValue)))
                        .animation(.easeOut(duration: 0.1), value: levelValue)
                }
            }
            .frame(height: 8)

            if let error = model.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }

            if model.canStop {
                Button {
                    model.stopRecording()
                } label: {
                    Label("Остановить и распознать", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else if model.canStart {
                Button {
                    model.startRecording()
                } label: {
                    Label(primaryButtonTitle, systemImage: "mic.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(model.phase == .preparing ? "Подготовка модели и микрофона…" : "Финальное распознавание…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }

            if model.isBusy {
                Button(role: .cancel) {
                    model.cancel()
                } label: {
                    Text("Отмена")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private var transcriptSection: some View {
        if model.isRecording && !model.liveTranscript.isEmpty {
            transcriptCard(
                title: "Текущий текст",
                text: model.liveTranscript,
                footnote: "Предварительный результат. Итог появится после остановки."
            )
        }

        if !model.finalTranscript.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Результат")
                        .font(.headline)
                    Spacer()
                    if model.copiedToClipboard {
                        Label("В буфере", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
                Text(model.finalTranscript)
                    .font(.body)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.copiedToClipboard {
                    Label("Скопировано в буфер обмена. Вставьте вручную в нужное поле.", systemImage: "doc.on.doc.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    model.copyFinalTextToPasteboard()
                } label: {
                    Label("Копировать ещё раз", systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func transcriptCard(title: String, text: String, footnote: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            Text(text)
                .font(.body)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(footnote)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var privacyNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Офлайн и приватно", systemImage: "lock.shield")
                .font(.subheadline.weight(.semibold))
            Text("Аудио буферизуется только в оперативной памяти, не записывается в файлы и никуда не отправляется. Распознавание выполняет встроенная модель TinyASR на устройстве.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Приложение не вставляет текст в чужие поля автоматически: после распознавания текст лежит в буфере обмена, вернитесь в нужное приложение и вставьте его вручную.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusTitle: String {
        switch model.phase {
        case .idle: return "Готово к диктовке"
        case .preparing: return "Подготовка…"
        case .recording: return "Идёт запись"
        case .transcribing: return "Распознавание…"
        case .finished: return "Готово"
        case .failed: return "Не получилось"
        }
    }

    private var primaryButtonTitle: String {
        switch model.phase {
        case .finished: return "Повторить"
        case .failed: return "Попробовать снова"
        default: return "Начать диктовку"
        }
    }

    private var statusColor: Color {
        switch model.phase {
        case .recording: return .red
        case .finished: return .green
        case .failed: return .orange
        case .preparing, .transcribing: return .blue
        case .idle: return .secondary
        }
    }

    private var levelValue: Float {
        guard model.isRecording else { return 0 }
        return min(max(model.level, 0), 1)
    }

    private var formattedTime: String {
        let seconds = max(0, model.elapsedSeconds)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

#Preview {
    DictationView()
}
