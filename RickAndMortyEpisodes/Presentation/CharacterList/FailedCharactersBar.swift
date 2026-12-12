import SwiftUI

struct FailedCharactersBar: View {
    /// Space kept below the list's last row, so the bar doesn't cover it at standard text sizes.
    static let reservedHeight: CGFloat = 72

    let retry: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
            VStack(spacing: 8) { content }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var content: some View {
        Label {
            Text(.characterListFailedRows)
                .font(.subheadline)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        Button(.commonRetry, action: retry)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("characterList.retry")
    }
}

#Preview {
    List { Text(verbatim: "Row") }
        .overlay(alignment: .bottom) { FailedCharactersBar {} }
}
