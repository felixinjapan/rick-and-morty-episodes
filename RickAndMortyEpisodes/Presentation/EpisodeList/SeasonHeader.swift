import SwiftUI

struct SeasonHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let season: Int?
    let count: Int

    var body: some View {
        // Stacked at accessibility sizes, where side by side the title breaks mid-word.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout())
        layout {
            Text(season.map { .episodeListSeason($0) } ?? .episodeListOtherEpisodes)
                .textCase(.uppercase)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(.episodeListSeasonCount(count))
                .textCase(nil)
                .multilineTextAlignment(.trailing)
        }
        .foregroundStyle(.primary.opacity(0.7))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

#if DEBUG
#Preview {
    List {
        Section {
            EpisodeRow(episode: .preview)
        } header: {
            SeasonHeader(season: 1, count: 11)
        }
    }
}
#endif
