import SwiftUI

struct EpisodeSummaryView: View {
    let episode: Episode

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(episode.code)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.7))
                    .accessibilityLabel(episode.spokenCode)
                Text(episode.name)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(episode.airedDateLabel)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "calendar")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary.opacity(0.7))
                .padding(10)
                .background(.tint.opacity(0.10), in: .rect(cornerRadius: 12))
            }
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
    }
}

#if DEBUG
#Preview {
    List { EpisodeSummaryView(episode: PreviewData.episode) }
}
#endif
