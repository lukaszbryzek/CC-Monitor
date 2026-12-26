import Foundation

/// Chooses how often to poll the usage endpoint from how recently Claude Code was active.
///
/// The session and weekly numbers arrive through the status line without any request, so
/// the endpoint is only needed for model limits and for usage outside Claude Code.
public enum RefreshPolicy {
    public static func interval(sinceLastActivity elapsed: TimeInterval) -> Double {
        elapsed <= 900 ? 300 : 900
    }
}
