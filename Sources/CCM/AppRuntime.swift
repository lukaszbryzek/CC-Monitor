import AppKit
import CCMCore
import Foundation
import OSLog

@MainActor
final class AppRuntime {
    static let shared = AppRuntime()

    let store = UsageStore(fetcher: UsageClient(), cache: FileUsageSnapshotCache())
    let clock = MinuteClock()
    private let activity = MessageActivityMonitor()
    private let statusLine = StatusLineMonitor()
    private let connectivity = ConnectivityMonitor()
    private let logger = Logger(subsystem: "local.ccm.menubar", category: "lifecycle")
    private var wakeObserver: NSObjectProtocol?
    private var started = false
    private var generation = 0

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        generation += 1
        let generation = generation

        let defaults = UserDefaults.standard
        connectivity.onBecameOnline = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.started, self.generation == generation else { return }
                await self.store.refresh(trigger: .connectivity)
            }
        }
        connectivity.start()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.started, self.generation == generation else { return }
                await self.store.refresh(trigger: .wake)
            }
        }
        activity.onMessage = { [weak self] in self?.store.reschedule() }
        activity.start()
        statusLine.onLimits = { [weak self] limits, date in self?.store.apply(limits, at: date) }
        statusLine.start()
        store.start { [activity, statusLine] in
            // The status line also reports during long answers, when no message is sent.
            let lastActivity = max(activity.lastMessageAt, statusLine.lastUpdateAt)
            return RefreshPolicy.interval(sinceLastActivity: Date().timeIntervalSince(lastActivity))
        }
        clock.start()

        if !defaults.bool(forKey: "didFirstRun") {
            switch LoginItem.setEnabled(true) {
            case .applied, .pendingApproval:
                defaults.set(true, forKey: "didFirstRun")
            case .failed:
                break
            }
        }
        logger.info("Application runtime started")
    }

    func stop() {
        guard started else { return }
        started = false
        generation += 1
        store.stop()
        clock.stop()
        activity.stop()
        statusLine.stop()
        connectivity.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        logger.info("Application runtime stopped")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppRuntime.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppRuntime.shared.stop()
    }
}
