// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Языки, поддерживаемые закреплённым пакетом TinyASR `en-ru-uk`.
/// TinyASR распознаёт ровно один язык за сессию; выбор языка задаётся явно.
enum DictationLanguage: String, CaseIterable, Identifiable {
    case ru
    case uk
    case en

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ru: return "Русский"
        case .uk: return "Українська"
        case .en: return "English"
        }
    }

    /// Код языка, который принимает `tinyasr_session_new`.
    var asrCode: String { rawValue }
}
