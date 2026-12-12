import SwiftUI

struct EpisodeListFooter: View {
    let footer: EpisodeListViewModel.Footer
    let loadNextPage: () async -> Void

    var body: some View {
        Group {
            switch footer {
            // The list shows placeholder rows while a page loads.
            case .none, .loading:
                EmptyView()
            case .failed(let message):
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.primary.opacity(0.7))
                        .multilineTextAlignment(.center)
                    Button(.commonRetry) {
                        Task { await loadNextPage() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
            case .endReached(let count):
                Text(.episodeListEndOfList(count))
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("episodeList.endOfList")
            }
        }
        .padding(.vertical, 12)
    }
}

#Preview("Failed and end of list") {
    List {
        EpisodeListFooter(footer: .failed(message: RepositoryError.offline.userMessage)) {}
        EpisodeListFooter(footer: .endReached(count: 51)) {}
    }
}
