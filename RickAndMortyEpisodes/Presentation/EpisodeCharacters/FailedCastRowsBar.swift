import SwiftUI

/// Floats over the bottom of the cast list while visible rows have failed, so they can be loaded
/// again without scrolling. Floating keeps the rows from moving when it appears.
struct FailedCastRowsBar: View {
    /// Space kept below the list's last row so the bar never has to cover it.
    static let reservedHeight: CGFloat = 72

    let retry: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
            VStack(spacing: 8) { content }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var content: some View {
        Label {
            Text(.episodeCharactersFailedRows)
                .font(.subheadline)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        Button(.commonRetry, action: retry)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("episodeCharacters.retry")
    }
}

#if DEBUG
#Preview {
    List { Text(verbatim: "Row") }
        .overlay(alignment: .bottom) { FailedCastRowsBar {} }
}
#endif
