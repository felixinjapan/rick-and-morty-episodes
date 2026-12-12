import SwiftUI

struct LastUpdatedLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let date: Date
    let isRefreshing: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRefreshing {
                ProgressView().controlSize(.mini)
                Text(.episodeListUpdating)
            } else {
                Text(.episodeListLastUpdated(date.formatted(date: .abbreviated, time: .shortened)))
                    .accessibilityIdentifier("episodeList.lastUpdated")
            }
        }
        .font(.caption)
        .foregroundStyle(.primary.opacity(0.7))
        // Size to the text so the toolbar doesn't truncate it to "Las…".
        // At accessibility sizes the text can be wider than the screen, so there it wraps instead.
        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
        .multilineTextAlignment(.center)
    }
}

#Preview("Idle and refreshing") {
    VStack(spacing: 24) {
        LastUpdatedLabel(date: .now, isRefreshing: false)
        LastUpdatedLabel(date: .now, isRefreshing: true)
    }
}
