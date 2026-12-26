import Foundation
import Observation

/// Publishes the current time periodically so the menu bar countdown keeps moving
/// between usage refreshes, and while they are failing.
@MainActor
@Observable
final class MinuteClock {
    private(set) var now = Date()
    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        now = Date()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.now = Date()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}
