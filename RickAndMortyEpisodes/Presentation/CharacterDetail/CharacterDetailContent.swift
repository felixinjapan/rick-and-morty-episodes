import SwiftUI

struct CharacterDetailContent: View {
    let character: CharacterDetails
    let portraitPhase: CharacterPortraitPhase

    var body: some View {
        List {
            profileSection
            detailsSection
        }
    }

    private var profileSection: some View {
        Section {
            VStack(spacing: 16) {
                CharacterPortraitContent(name: character.name, size: 200, phase: portraitPhase)
                Text(character.name)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("characterDetail.name")
                HStack(spacing: 6) {
                    // Only the dot carries the color: system green and red are too light to
                    // read as 15 pt text on white, and the label already names the status.
                    Image(systemName: "circle.fill")
                        .font(.caption2)
                        .imageScale(.small)
                        .foregroundStyle(character.status.color)
                        .accessibilityHidden(true)
                    Text(character.status.title)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("characterDetail.status")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    private var detailsSection: some View {
        Section(.characterDetailDetails) {
            detailRow(.characterDetailSpecies, value: Text(character.species))
            detailRow(.characterDetailOrigin, value: Text(character.originName))
            detailRow(.characterDetailAppearsIn, value: Text(.characterDetailEpisodeCount(character.episodeCount)))
                .accessibilityIdentifier("characterDetail.episodeCount")
        }
    }

    private func detailRow(_ title: LocalizedStringResource, value: Text) -> some View {
        LabeledContent {
            value.foregroundStyle(.primary)
        } label: {
            Text(title)
        }
    }
}
