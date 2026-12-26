import SwiftUI
import CCMCore

func badgeColors(for zone: UsageZone) -> (background: Color, text: Color) {
    switch zone {
    case .green: return (Color(red: 0.11, green: 0.52, blue: 0.24), .white)
    case .amber: return (Color(red: 1.0, green: 0.65, blue: 0.0), .black)
    case .red: return (Color(red: 0.80, green: 0.12, blue: 0.12), .white)
    case .critical: return (.black, Color(red: 1.0, green: 0.27, blue: 0.23))
    }
}

/// Fill color of a usage bar, readable on both light and dark backgrounds.
func barColor(for zone: UsageZone) -> Color {
    let badge = badgeColors(for: zone)
    return zone == .critical ? badge.text : badge.background
}
