import SwiftUI
import CCMCore

struct SettingsView: View {
    @AppStorage(SettingsKeys.showSessionPercent) private var showSession = true
    @AppStorage(SettingsKeys.showCountdown) private var showCountdown = true
    @AppStorage(SettingsKeys.showWeekly) private var showWeekly = true
    @AppStorage(SettingsKeys.menuBarTextColor) private var textColor = MenuBarTextColor.auto.rawValue
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginItemMessage: String?

    var body: some View {
        Form {
            Section("Menu bar") {
                Toggle("5-hour %", isOn: $showSession)
                Toggle("Countdown to reset", isOn: $showCountdown)
                Toggle("Weekly %", isOn: $showWeekly)
                Picker("Text color", selection: $textColor) {
                    ForEach(MenuBarTextColor.allCases, id: \.rawValue) { opt in
                        Text(opt.label).tag(opt.rawValue)
                    }
                }
            }
            Section("Behavior") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        guard on != LoginItem.isEnabled || (!on && LoginItem.requiresApproval) else {
                            return
                        }
                        switch LoginItem.setEnabled(on) {
                        case .applied:
                            loginItemMessage = nil
                        case .pendingApproval:
                            loginItemMessage = "Approve CCM in System Settings > General > Login Items."
                        case .failed:
                            launchAtLogin = LoginItem.isEnabled
                            loginItemMessage = "The launch-at-login setting could not be changed."
                        }
                    }
                if let loginItemMessage {
                    Text(loginItemMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .padding()
        .onAppear {
            launchAtLogin = LoginItem.isEnabled
            loginItemMessage = LoginItem.requiresApproval
                ? "Approve CCM in System Settings > General > Login Items."
                : nil
        }
    }
}
