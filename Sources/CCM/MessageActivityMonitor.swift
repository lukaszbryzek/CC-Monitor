import Foundation

/// Learns when the user last sent a Claude Code message.
///
/// A `UserPromptSubmit` hook touches a marker file. The file's modification date is the
/// message time, so it survives app restarts.
@MainActor
final class MessageActivityMonitor {
    private(set) var lastMessageAt = Date.distantPast
    var onMessage: (() -> Void)?

    private let watcher = FileWatcher(name: "last-message")

    func start() {
        watcher.onChange = { [weak self] in self?.markerChanged() }
        watcher.start()
        lastMessageAt = watcher.modificationDate ?? .distantPast
    }

    func stop() {
        watcher.stop()
    }

    private func markerChanged() {
        guard let modified = watcher.modificationDate, modified > lastMessageAt else { return }
        lastMessageAt = modified
        onMessage?()
    }
}
