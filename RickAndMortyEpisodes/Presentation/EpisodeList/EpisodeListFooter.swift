import SwiftUI

struct EpisodeListFooter: View {
    let footer: EpisodeListViewModel.Footer
    /// The screen shows its own spinner, so this one only has to keep the page request alive.
    let isFirstPage: Bool
    let viewport: CGRect
    let loadNextPage: () async -> Void
    @State private var isNearViewport = false

    var body: some View {
        // The transform captures a copy so it doesn't capture the view itself.
        let viewport = viewport
        let prefetchTrigger = FooterPrefetchTrigger()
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
                    .task(id: isNearViewport ? page : nil) {
                        guard isNearViewport, !Task.isCancelled else { return }
                        await loadNextPage()
                    }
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
        // Called only when near/not-near changes, so scrolling doesn't re-render the footer on every frame.
        .onGeometryChange(for: Bool.self) { proxy in
            prefetchTrigger.isNear(proxy.frame(in: .global), viewport: viewport)
        } action: { isNearViewport = $0 }
    }
}
