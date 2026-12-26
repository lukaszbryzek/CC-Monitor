import CCMCore
import Foundation

/// Receives the limits that the Claude Code status line command saves on every update.
@MainActor
final class StatusLineMonitor {
    private(set) var lastUpdateAt = Date.distantPast
    var onLimits: ((StatusLineLimits, Date) -> Void)?

    private let watcher = FileWatcher(name: "status-line-limits.json")

    func start() {
        watcher.onChange = { [weak self] in self?.readLimits() }
        watcher.start()
        readLimits()
    }

    func stop() {
        watcher.stop()
    }

    private func readLimits() {
        // Empty while the command is rewriting the file; its write triggers another event.
        guard let data = try? Data(contentsOf: watcher.fileURL),
              let limits = StatusLineLimits(json: data),
              let modified = watcher.modificationDate else { return }
        lastUpdateAt = modified
        onLimits?(limits, modified)
    }
}
