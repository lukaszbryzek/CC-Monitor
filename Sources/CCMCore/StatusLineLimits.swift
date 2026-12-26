import Foundation

/// The `rate_limits` object Claude Code passes to its status line command.
///
/// It costs no request, but covers only the session and the all-models week. Each open
/// Claude Code session reports what it last saw, so a reading may be older than ours.
public struct StatusLineLimits: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public let percent: Double
        public let resetsAt: Date
        public init(percent: Double, resetsAt: Date) {
            self.percent = percent; self.resetsAt = resetsAt
        }
    }

    public let session: Window?
    public let weeklyAll: Window?

    public init(session: Window?, weeklyAll: Window?) {
        self.session = session; self.weeklyAll = weeklyAll
    }

    /// Nil when the data is not valid JSON or holds neither window.
    public init?(json data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        session = Self.window(root["five_hour"])
        weeklyAll = Self.window(root["seven_day"])
        if session == nil && weeklyAll == nil { return nil }
    }

    /// Combines this reading with `snapshot`, keeping the model limits and credits that
    /// only the usage endpoint reports. Nil when there is not enough data for a snapshot.
    public func merged(into snapshot: UsageSnapshot?, at date: Date) -> UsageSnapshot? {
        guard let session = Self.newer(session, than: snapshot?.session),
              let weeklyAll = Self.newer(weeklyAll, than: snapshot?.weeklyAll) else { return nil }
        return UsageSnapshot(session: session, weeklyAll: weeklyAll,
                             modelWeekly: snapshot?.modelWeekly ?? [],
                             credits: snapshot?.credits,
                             fetchedAt: max(date, snapshot?.fetchedAt ?? date))
    }

    /// Two reset times closer than this belong to the same window.
    private static let sameWindowTolerance: TimeInterval = 300

    /// Usage only grows within one window, so the higher percentage is the newer one.
    private static func newer(_ reading: Window?, than current: UsageWindow?) -> UsageWindow? {
        guard let reading else { return current }
        guard let current else {
            return UsageWindow(percent: reading.percent, resetsAt: reading.resetsAt)
        }
        let shift = reading.resetsAt.timeIntervalSince(current.resetsAt)
        if shift > sameWindowTolerance {
            return UsageWindow(percent: reading.percent, resetsAt: reading.resetsAt)
        }
        guard shift >= -sameWindowTolerance, reading.percent > current.percent else {
            return current
        }
        return UsageWindow(percent: reading.percent, resetsAt: current.resetsAt)
    }

    private static func window(_ value: Any?) -> Window? {
        guard let object = value as? [String: Any],
              let percent = (object["used_percentage"] as? NSNumber)?.doubleValue,
              let reset = (object["resets_at"] as? NSNumber)?.doubleValue,
              percent.isFinite, (0...10_000).contains(percent),
              reset.isFinite, reset > 0 else { return nil }
        return Window(percent: percent, resetsAt: Date(timeIntervalSince1970: reset))
    }
}
