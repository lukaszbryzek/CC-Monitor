import SwiftUI
import AppKit
import CCMCore

/// The always-visible menu bar content. `MenuBarExtra` does not reliably render
/// a multi-element SwiftUI layout (or custom shapes) directly, so we rasterize the
/// composed view into a single colored `NSImage` (`isTemplate = false`) — this keeps
/// the session badge's color. Because a non-template image is shown as-is, the text
/// color can't auto-adapt to a wallpaper-darkened menu bar (which the appearance API
/// can't detect), so its color follows the user's "menu bar text color" setting.
struct MenuBarLabel: View {
    let state: UsageState
    let now: Date

    @AppStorage(SettingsKeys.showSessionPercent) private var showSession = true
    @AppStorage(SettingsKeys.showCountdown) private var showCountdown = true
    @AppStorage(SettingsKeys.showWeekly) private var showWeekly = true
    @AppStorage(SettingsKeys.menuBarTextColor) private var textColorMode = MenuBarTextColor.auto.rawValue

    var body: some View {
        Image(nsImage: rendered())
    }

    private var textColor: Color {
        switch MenuBarTextColor(rawValue: textColorMode) ?? .auto {
        case .light: return .white
        case .dark: return .black
        case .auto:
            let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark ? .white : .black
        }
    }

    @MainActor
    private func rendered() -> NSImage {
        let renderer = ImageRenderer(content: composed)
        renderer.scale = 2
        guard let cg = renderer.cgImage else {
            return NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "CCM")
                ?? NSImage(size: NSSize(width: 15, height: 15))
        }
        let image = NSImage(
            cgImage: cg,
            size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2)
        )
        image.isTemplate = false
        return image
    }

    @ViewBuilder
    private var composed: some View {
        switch state {
        case .loading, .needsAuth, .unavailable:
            placeholder
        case .ok(let snap):
            content(snap, dim: false)
        case .stale(let snap, _):
            content(snap, dim: true)
        }
    }

    @ViewBuilder
    private func content(_ snap: UsageSnapshot, dim: Bool) -> some View {
        HStack(spacing: 4) {
            if !showSession && !showCountdown && !showWeekly {
                placeholder
            }
            if showSession || showCountdown {
                sessionBadge(snap.session)
            }
            if showWeekly {
                Text(weeklyText(snap))
                    .fixedSize()
                    .foregroundStyle(textColor)
            }
        }
        .font(.system(size: 13).monospacedDigit())
        .opacity(dim ? 0.5 : 1)
        .padding(.vertical, 1)
        .padding(.horizontal, 2)
    }

    /// Shown when there is no usage to display, so the menu bar item stays clickable.
    private var placeholder: some View {
        Text("—")
            .font(.system(size: 13))
            .foregroundStyle(textColor)
            .padding(.horizontal, 4)
    }

    /// 5-hour session: "<used>%/<minutes left>m" on a background colored by usage.
    private func sessionBadge(_ session: UsageWindow) -> some View {
        let colors = badgeColors(for: UsageZone(percent: session.percent))
        var parts: [String] = []
        if showSession { parts.append("\(Format.percent(session.percent))%") }
        if showCountdown { parts.append("\(Format.minutes(to: session.resetsAt, now: now))m") }
        return Text(parts.joined(separator: "/"))
            .fontWeight(.medium)
            .fixedSize()
            .foregroundStyle(colors.text)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(colors.background, in: RoundedRectangle(cornerRadius: 4))
    }

    /// Weekly: "<all models>%/<Fable>%", with a dash when the plan reports no Fable limit.
    private func weeklyText(_ snap: UsageSnapshot) -> String {
        let fable = snap.modelWeekly
            .first { $0.displayName.localizedCaseInsensitiveContains("fable") }
            .map { "\(Format.percent($0.percent))%" } ?? "—"
        return "\(Format.percent(snap.weeklyAll.percent))%/\(fable)"
    }
}
