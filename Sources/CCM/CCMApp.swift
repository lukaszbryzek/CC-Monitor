import SwiftUI
import AppKit
import CCMCore

@main
struct CCMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let runtime = AppRuntime.shared

    init() {
        SettingsKeys.registerDefaults()
    }

    var body: some Scene {
        MenuBarExtra {
            DropdownView(store: runtime.store)
        } label: {
            MenuBarLabel(state: runtime.store.state, now: runtime.clock.now)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}
