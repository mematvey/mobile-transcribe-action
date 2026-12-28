// SPDX-License-Identifier: GPL-3.0-or-later
import AppIntents

/// AppIntent для Action Button / Shortcuts: открывает приложение и ставит запрос на старт диктовки.
struct StartDictationIntent: AppIntent {
    static var title: LocalizedStringResource = "Начать диктовку"

    static var description = IntentDescription("Открывает экран диктовки MobileTranscribeAction и запускает запись с микрофона.")

    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        DictationLaunchCenter.shared.requestStart()
        return .result()
    }
}

/// Провайдер App Shortcuts, доступных в том числе с Action Button.
struct DictationShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        [
            AppShortcut(
                intent: StartDictationIntent(),
                phrases: [
                    "Начать диктовку в \(.applicationName)",
                    "Надиктовать в \(.applicationName)"
                ],
                shortTitle: "Начать диктовку",
                systemImageName: "mic.fill"
            )
        ]
    }
}
