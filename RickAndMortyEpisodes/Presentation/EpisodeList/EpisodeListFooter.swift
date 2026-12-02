import SwiftUI

struct EpisodeListFooter: View {
    let footer: EpisodeListViewModel.Footer
    /// The screen shows its own spinner, so this one only has to keep the page request alive.
    let isFirstPage: Bool
    let loadNextPage: () async -> Void

    var body: some View {
        Group {
            switch footer {
            case .none:
                EmptyView()
            case .loading(let page):
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .opacity(isFirstPage ? 0 : 1)
                    .accessibilityHidden(isFirstPage)
                    .accessibilityLabel(.episodeListLoadingMore)
                    // List creates the footer row as it nears the screen, so this starts the next
                    // page before the user reaches the bottom.
                    .task(id: page) { await loadNextPage() }
            case .failed(let message):
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("episodeList.endOfList")
            }
        }
        .padding(.vertical, 12)
    }
}
