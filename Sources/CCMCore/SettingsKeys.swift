import Foundation

public enum SettingsKeys {
    public static let showSessionPercent = "showSessionPercent"
    public static let showCountdown = "showCountdown"
    public static let showWeekly = "showWeekly"
    public static let menuBarTextColor = "menuBarTextColor" // stores MenuBarTextColor.rawValue

    /// Register defaults: all display elements on, automatic text color.
    public static func registerDefaults(_ defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            showSessionPercent: true,
            showCountdown: true,
            showWeekly: true,
            menuBarTextColor: MenuBarTextColor.auto.rawValue,
        ])
    }
}

public enum MenuBarTextColor: String, CaseIterable {
    case auto, light, dark
    public var label: String {
        switch self {
        case .auto: return "Automatic"
        case .light: return "Light (white)"
        case .dark: return "Dark (black)"
        }
    }
}
