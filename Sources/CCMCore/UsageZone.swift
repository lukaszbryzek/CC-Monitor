import Foundation

/// Color zone of a usage percentage, shared by the menu bar and the dropdown.
public enum UsageZone: Equatable, Sendable {
    case green, amber, red, critical

    public init(percent: Double) {
        switch percent {
        case ..<50: self = .green
        case 50..<70: self = .amber
        case 70..<90: self = .red
        default: self = .critical
        }
    }
}
