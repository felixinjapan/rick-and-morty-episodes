import SwiftUI

struct RefreshErrorBanner: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.episodeListRefreshErrorTitle)
                        .font(.subheadline.weight(.semibold))
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
            }
            .accessibilityIdentifier("episodeList.refreshError")

            Button(.commonRetry) { Task { await retry() } }
                .buttonStyle(.bordered)
        }
    }
}
