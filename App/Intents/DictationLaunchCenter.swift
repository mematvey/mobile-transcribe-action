// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Combine

/// Потокобезопасная точка передачи запроса «начать диктовку» из AppIntent или URL
/// в активное приложение. Сам AppIntent не запускает запись: iOS сначала открывает
/// приложение и активирует сцену, а фактический старт выполняет ViewModel.
final class DictationLaunchCenter: ObservableObject {
    static let shared = DictationLaunchCenter()

    /// Увеличивается на главном потоке после каждого запроса на старт.
    @Published private(set) var requestCounter: Int = 0

    private let lock = NSLock()
    private var pendingStart = false

    init() {}

    /// Помечает запрос на старт и уведомляет подписчиков на главном потоке.
    func requestStart() {
        lock.lock()
        pendingStart = true
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.requestCounter += 1
        }
    }

    /// Атомарно забирает и сбрасывает флаг ожидающего старта.
    func consumePendingStart() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let value = pendingStart
        pendingStart = false
        return value
    }
}
