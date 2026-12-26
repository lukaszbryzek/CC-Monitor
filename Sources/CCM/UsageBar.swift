import CCMCore
import SwiftUI

/// Horizontal bar filled up to the used percentage.
struct UsageBar: View {
    let percent: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                Capsule()
                    .fill(barColor(for: UsageZone(percent: percent)))
                    .frame(width: geometry.size.width * min(max(percent / 100, 0), 1))
            }
        }
        .frame(height: 6)
    }
}
