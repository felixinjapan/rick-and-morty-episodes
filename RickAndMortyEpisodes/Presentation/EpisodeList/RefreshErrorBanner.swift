import SwiftUI

struct RefreshErrorBanner: View {
    let message: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(.episodeListRefreshErrorTitle)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.7))
            }
        } icon: {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
        }
        .accessibilityIdentifier("episodeList.refreshError")
    }
}

#Preview {
    List { RefreshErrorBanner(message: RepositoryError.offline.userMessage) }
}
