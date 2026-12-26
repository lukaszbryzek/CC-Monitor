import Foundation
import Observation
import OSLog

public enum RefreshTrigger: String, Sendable {
    case poll, menuOpen, manual, connectivity, wake
}

@MainActor
@Observable
public final class UsageStore {
    public private(set) var state: UsageState = .loading
    public private(set) var isRefreshing = false
    public private(set) var lastError: UsageError?
    public private(set) var lastAttemptAt: Date?
    public private(set) var nextRetryAt: Date?

    private let fetcher: UsageFetching
    private let now: @Sendable () -> Date
    private let jitter: @Sendable (ClosedRange<Double>) -> Double
    private let cache: (any UsageSnapshotCaching)?
    private let requestTimeoutSeconds: Double
    private var pollTask: Task<Void, Never>?
    private var pollInterval: @MainActor () -> Double = { 60 }
    private var refreshTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var followUpTask: Task<Void, Never>?
    private var activeRequestID: UUID?
    private var waiters: [UUID: [UUID: CheckedContinuation<Void, Never>]] = [:]
    private var pendingConnectivityRefresh = false
    private var lastStatusLineAt = Date.distantPast
    private var consecutiveTransientFailures = 0
    private var consecutiveRateLimits = 0
    private var consecutiveAuthFailures = 0
    private let logger = Logger(subsystem: "local.ccm.menubar", category: "usage-store")

    /// Waits after consecutive 429s, regardless of how long the server asks us to wait:
    /// 5, 10, 15, 30, then 60 minutes. The last one repeats until a request succeeds.
    static let rateLimitBackoffs: [Double] = [300, 600, 900, 1800, 3600]
    /// How long a status line reading keeps the data current while the endpoint fails.
    static let statusLineFreshness: TimeInterval = 300
    /// Poll cadence while waiting for Claude Code to refresh an expired token.
    static let expiredTokenPollSeconds: Double = 30

    /// Current delay requested by retry policy. 0 when not backing off.
    public private(set) var backoffSeconds: Double = 0

    public init(fetcher: UsageFetching,
                now: @escaping @Sendable () -> Date = { Date() },
                jitter: @escaping @Sendable (ClosedRange<Double>) -> Double = {
                    Double.random(in: $0)
                },
                cache: (any UsageSnapshotCaching)? = nil,
                maximumCacheAge: TimeInterval = 24 * 60 * 60,
                requestTimeoutSeconds: Double = 35) {
        self.fetcher = fetcher
        self.now = now
        self.jitter = jitter
        self.cache = cache
        self.requestTimeoutSeconds = requestTimeoutSeconds.isFinite
            ? min(max(requestTimeoutSeconds, 0.01), 300)
            : 35
        let cacheAge = maximumCacheAge.isFinite && maximumCacheAge >= 0
            ? maximumCacheAge
            : 24 * 60 * 60
        if let snapshot = try? cache?.load(),
           (-300...cacheAge).contains(now().timeIntervalSince(snapshot.fetchedAt)) {
            state = .stale(snapshot, since: snapshot.fetchedAt)
        }
    }

    public func refresh(trigger: RefreshTrigger = .manual) async {
        guard !Task.isCancelled else { return }
        if let requestID = activeRequestID {
            if trigger == .connectivity { pendingConnectivityRefresh = true }
            await waitForCompletion(of: requestID)
            return
        }

        let startedAt = now()
        if let nextRetryAt, nextRetryAt > startedAt {
            // A manual refresh is one deliberate request and can't loop, so it always
            // wins over the backoff — being told to wait 48 minutes with no way to ask
            // again is worse than the request it saves. Automatic triggers stay gated,
            // except reconnecting after a connectivity failure.
            let overrides = trigger == .manual
                || (trigger == .connectivity && Self.isConnectivityFailure(lastError))
            guard overrides else { return }
            self.nextRetryAt = nil
            backoffSeconds = 0
        }

        let requestID = UUID()
        activeRequestID = requestID
        isRefreshing = true
        lastAttemptAt = startedAt
        let fetcher = self.fetcher
        logger.debug("Refresh started; trigger=\(trigger.rawValue, privacy: .public)")

        let task = Task { [weak self] in
            let result = await fetcher.fetch()
            guard let self else { return }
            self.complete(result, requestID: requestID, startedAt: startedAt)
        }
        refreshTask = task
        watchdogTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(self?.requestTimeoutSeconds ?? 35))
            } catch {
                return
            }
            self?.requestTimedOut(requestID: requestID)
        }
        await waitForCompletion(of: requestID)
    }

    /// Takes over the session and weekly numbers reported by the Claude Code status line.
    /// No request is involved, so the retry policy is left alone.
    public func apply(_ limits: StatusLineLimits, at date: Date) {
        let current: UsageSnapshot?
        switch state {
        case .ok(let snapshot), .stale(let snapshot, _): current = snapshot
        case .loading, .needsAuth, .unavailable: current = nil
        }
        guard let snapshot = limits.merged(into: current, at: date) else { return }
        lastStatusLineAt = max(lastStatusLineAt, date)
        if hasFreshStatusLine(at: now()) {
            state = .ok(snapshot)
        } else if case .ok = state {
            state = .ok(snapshot)
        } else {
            state = .stale(snapshot, since: snapshot.fetchedAt)
        }
        logger.debug("Applied status line limits")
        persist(snapshot)
    }

    private func hasFreshStatusLine(at date: Date) -> Bool {
        date.timeIntervalSince(lastStatusLineAt) <= Self.statusLineFreshness
    }

    /// Maps a fetch result to the next state. A failed fetch does not mark the numbers
    /// as stale while the status line keeps them current.
    private func updateState(with result: Result<UsageSnapshot, UsageError>, at date: Date) {
        if case .failure = result, case .ok = state, hasFreshStatusLine(at: date) { return }
        state = Reducer.map(result, previous: state, now: date)
    }

    private func persist(_ snapshot: UsageSnapshot) {
        do {
            try cache?.save(snapshot)
        } catch {
            logger.error("Could not persist usage snapshot: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Starts polling. `interval` is asked again before every wait, so the cadence can
    /// change while polling runs.
    public func start(interval: @escaping @MainActor () -> Double) {
        pollInterval = interval
        poll(after: 0)
    }

    /// Re-plans the next poll with the current interval, counted from the last attempt.
    /// Retry backoff still applies.
    public func reschedule() {
        guard pollTask != nil else { return }
        let elapsed = lastAttemptAt.map { max(0, now().timeIntervalSince($0)) } ?? 0
        poll(after: nextPollDelay(elapsed: elapsed))
    }

    private func poll(after initialDelay: Double) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var delay = initialDelay
            while !Task.isCancelled {
                if delay > 0 {
                    do {
                        try await Task.sleep(for: .seconds(delay))
                    } catch {
                        return
                    }
                }
                guard let self else { return }
                await self.refresh(trigger: .poll)
                guard !Task.isCancelled else { return }
                delay = max(self.nextPollDelay(elapsed: 0), 1)
                self.logger.debug("Next poll in \(delay, privacy: .public)s")
            }
        }
    }

    private func nextPollDelay(elapsed: Double) -> Double {
        let interval = Self.normalizedInterval(pollInterval())
        // Re-checking an expired token is a local Keychain read, not a request, so poll
        // for the refreshed one faster than the regular interval — the app should come
        // back to life shortly after Claude Code runs.
        if lastError == .tokenExpired {
            return max(0, min(interval, Self.expiredTokenPollSeconds) - elapsed)
        }
        let retryDelay = nextRetryAt.map { max(0, $0.timeIntervalSince(now())) } ?? 0
        return min(max(interval - elapsed, retryDelay, 0), 3600)
    }

    public func stop() {
        pollTask?.cancel()
        pollTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        followUpTask?.cancel()
        followUpTask = nil
        if let activeRequestID { resolveWaiters(for: activeRequestID) }
        activeRequestID = nil
        pendingConnectivityRefresh = false
        isRefreshing = false
    }

    private func complete(_ result: Result<UsageSnapshot, UsageError>,
                          requestID: UUID, startedAt: Date) {
        guard activeRequestID == requestID else { return }
        defer {
            watchdogTask?.cancel()
            watchdogTask = nil
            refreshTask = nil
            activeRequestID = nil
            isRefreshing = false
            resolveWaiters(for: requestID)
        }

        if case .failure(.cancelled) = result { return }
        let completedAt = now()
        updateRetryPolicy(for: result, at: completedAt)
        if case .failure(let error) = result {
            lastError = error
            logger.error("Refresh failed after \(completedAt.timeIntervalSince(startedAt), privacy: .public)s: \(String(describing: error), privacy: .public)")
        } else {
            lastError = nil
            logger.debug("Refresh completed in \(completedAt.timeIntervalSince(startedAt), privacy: .public)s")
        }
        updateState(with: result, at: completedAt)
        if case .success(let snapshot) = result { persist(snapshot) }
        schedulePendingRefresh(after: result)
    }

    private func requestTimedOut(requestID: UUID) {
        guard activeRequestID == requestID else { return }
        let task = refreshTask
        activeRequestID = nil
        refreshTask = nil
        watchdogTask = nil
        isRefreshing = false
        task?.cancel()

        let result: Result<UsageSnapshot, UsageError> = .failure(.requestTimeout)
        let completedAt = now()
        lastError = .requestTimeout
        updateRetryPolicy(for: result, at: completedAt)
        updateState(with: result, at: completedAt)
        logger.error("Refresh exceeded the request deadline")
        schedulePendingRefresh(after: result)
        resolveWaiters(for: requestID)
    }

    private func schedulePendingRefresh(after result: Result<UsageSnapshot, UsageError>) {
        guard pendingConnectivityRefresh else { return }
        pendingConnectivityRefresh = false
        guard case .failure(let error) = result, Self.isConnectivityFailure(error) else {
            return
        }
        nextRetryAt = nil
        backoffSeconds = 0
        followUpTask?.cancel()
        followUpTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refresh(trigger: .connectivity)
        }
    }

    private func waitForCompletion(of requestID: UUID) async {
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled, activeRequestID == requestID else {
                    continuation.resume()
                    return
                }
                waiters[requestID, default: [:]][waiterID] = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(waiterID, for: requestID)
            }
        }
    }

    private func resolveWaiters(for requestID: UUID) {
        guard let continuations = waiters.removeValue(forKey: requestID) else { return }
        continuations.values.forEach { $0.resume() }
    }

    private func cancelWaiter(_ waiterID: UUID, for requestID: UUID) {
        guard let continuation = waiters[requestID]?.removeValue(forKey: waiterID) else { return }
        if waiters[requestID]?.isEmpty == true { waiters.removeValue(forKey: requestID) }
        continuation.resume()
    }

    private static func isConnectivityFailure(_ error: UsageError?) -> Bool {
        switch error {
        case .network, .transport, .requestTimeout:
            return true
        default:
            return false
        }
    }

    /// Per-family attempt counters, so rate-limit and auth backoff each escalate on
    /// their own history rather than on one shared "something went wrong" tally.
    private func trackConsecutiveFailures(for result: Result<UsageSnapshot, UsageError>) {
        guard case .failure(let error) = result else {
            consecutiveRateLimits = 0
            consecutiveAuthFailures = 0
            return
        }
        switch error {
        case .cancelled:
            break  // an abandoned attempt is evidence of nothing
        case .rateLimited:
            consecutiveRateLimits += 1
            consecutiveAuthFailures = 0
        case .unauthorized, .forbidden:
            consecutiveAuthFailures += 1
            consecutiveRateLimits = 0
        default:
            consecutiveRateLimits = 0
            consecutiveAuthFailures = 0
        }
    }

    private func updateRetryPolicy(for result: Result<UsageSnapshot, UsageError>, at date: Date) {
        trackConsecutiveFailures(for: result)

        switch result {
        case .success:
            consecutiveTransientFailures = 0
            backoffSeconds = 0
            nextRetryAt = nil
        case .failure(.rateLimited):
            consecutiveTransientFailures += 1
            // Retry-After is not usable here: the endpoint sends 0 while it keeps
            // rejecting requests, and an hour after repeated auth failures although a
            // fresh token clears that at once. So the wait follows our own steps.
            let step = min(max(consecutiveRateLimits, 1), Self.rateLimitBackoffs.count) - 1
            backoffSeconds = Self.rateLimitBackoffs[step]
            nextRetryAt = date.addingTimeInterval(backoffSeconds)
        case .failure(.network), .failure(.transport), .failure(.credentialTimeout),
             .failure(.requestTimeout):
            consecutiveTransientFailures += 1
            let exponent = min(consecutiveTransientFailures - 1, 5)
            let base = min(15 * pow(2, Double(exponent)), 300)
            let jitterValue = jitter(0...(base * 0.2))
            backoffSeconds = base + (jitterValue.isFinite ? min(max(jitterValue, 0), base * 0.2) : 0)
            nextRetryAt = date.addingTimeInterval(backoffSeconds)
        case .failure(.httpStatus(let status)) where status == 408 || status >= 500:
            consecutiveTransientFailures += 1
            let exponent = min(consecutiveTransientFailures - 1, 5)
            let base = min(15 * pow(2, Double(exponent)), 300)
            let jitterValue = jitter(0...(base * 0.2))
            backoffSeconds = base + (jitterValue.isFinite ? min(max(jitterValue, 0), base * 0.2) : 0)
            nextRetryAt = date.addingTimeInterval(backoffSeconds)
        case .failure(.decoding), .failure(.responseTooLarge):
            consecutiveTransientFailures += 1
            backoffSeconds = 300
            nextRetryAt = date.addingTimeInterval(backoffSeconds)
        case .failure(.cancelled):
            break
        case .failure(.unauthorized), .failure(.forbidden):
            // A token the server actively rejects must not be re-sent on every poll
            // tick: that is what earns the hour-long 429 lockout. Back off hard and
            // let the local expiry check (or a manual refresh) drive recovery.
            consecutiveTransientFailures = 0
            let exponent = min(max(consecutiveAuthFailures - 1, 0), 4)
            backoffSeconds = min(120 * pow(2, Double(exponent)), 1800)
            nextRetryAt = date.addingTimeInterval(backoffSeconds)
        case .failure(.tokenExpired):
            // Detected without a request, so re-checking is free — no backoff. The
            // next poll picks the token up the moment Claude Code refreshes it.
            consecutiveTransientFailures = 0
            backoffSeconds = 0
            nextRetryAt = nil
        case .failure(.noToken), .failure(.credentialAccess), .failure(.httpStatus):
            consecutiveTransientFailures = 0
            backoffSeconds = 0
            nextRetryAt = nil
        }
    }

    private static func normalizedInterval(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 60 }
        return value
    }
}
