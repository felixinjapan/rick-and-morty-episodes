import SwiftUI

/// Skeleton rows at the end of the list while a page loads.
/// The first row also starts the load when it appears.
struct EpisodeLoadingRows: View {
    /// Enough rows to fill a phone screen on the first load.
    private let rowCount = 8

    let page: Int
    let isFirstPage: Bool
    let loadNextPage: () async -> Void

    var body: some View {
        // List creates this row as it nears the screen, so the next page starts loading before the
        // user reaches the bottom.
        placeholderRow
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isFirstPage ? .episodeListLoading : .episodeListLoadingMore)
            .task(id: page) { await loadNextPage() }

        ForEach(1..<rowCount, id: \.self) { _ in
            placeholderRow
                .accessibilityHidden(true)
        }
    }

    private var placeholderRow: some View {
        EpisodeRow(episode: .placeholder)
            .redacted(reason: .placeholder)
    }
}

#Preview {
    List { EpisodeLoadingRows(page: 1, isFirstPage: true) {} }
}
