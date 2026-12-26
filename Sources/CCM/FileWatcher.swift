import Foundation
import OSLog

/// Reports changes of one file through kernel notifications, without polling.
@MainActor
final class FileWatcher {
    let fileURL: URL
    var onChange: (() -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private let logger = Logger(subsystem: "local.ccm.menubar", category: "file-watcher")

    /// Watches `name` in the app's Application Support folder, where Claude Code writes to.
    init(name: String) {
        fileURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CCM", isDirectory: true)
            .appendingPathComponent(name)
    }

    var modificationDate: Date? {
        try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date
    }

    func start() {
        guard source == nil else { return }
        createFileIfNeeded()
        let descriptor = open(fileURL.path, O_EVTONLY)
        guard descriptor >= 0 else {
            logger.error("Cannot watch \(self.fileURL.lastPathComponent, privacy: .public); errno=\(errno, privacy: .public)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.attrib, .write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.fileChanged() }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func fileChanged() {
        if let source, !source.data.isDisjoint(with: [.delete, .rename]) {
            // The descriptor still points at the removed file, so watch the new one.
            stop()
            start()
        }
        onChange?()
    }

    private func createFileIfNeeded() {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: fileURL.path) else { return }
        try? manager.createDirectory(at: fileURL.deletingLastPathComponent(),
                                     withIntermediateDirectories: true)
        manager.createFile(atPath: fileURL.path, contents: nil)
        // Dated 1970, so that creating the file does not count as activity.
        try? manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)],
                                   ofItemAtPath: fileURL.path)
    }
}
