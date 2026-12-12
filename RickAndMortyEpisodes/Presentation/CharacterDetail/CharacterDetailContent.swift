import SwiftUI

struct CharacterDetailContent: View {
    let id: Int
    /// `nil` while loading.
    let character: CharacterDetails?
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
                if let character {
                    profile(character)
                } else {
                    placeholderProfile
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func profile(_ character: CharacterDetails) -> some View {
        CharacterPortraitContent(name: character.name, size: 200, phase: portraitPhase)
        Text(character.name)
            .font(.title2.bold())
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("characterDetail.name")
        HStack(spacing: 6) {
            Image(systemName: "circle.fill")
                .font(.caption2)
                .imageScale(.small)
                .foregroundStyle(character.status.color)
                .accessibilityHidden(true)
            Text(character.status.title)
        }
        .font(.subheadline)
        .foregroundStyle(.primary.opacity(0.7))
        .accessibilityIdentifier("characterDetail.status")
    }

    @ViewBuilder
    private var placeholderProfile: some View {
        Image(systemName: "person.crop.square.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(.tertiary)
            .frame(width: 200, height: 200)
            .accessibilityHidden(true)
        Text(verbatim: "Character name")
            .font(.title2.bold())
            .redacted(reason: .placeholder)
        Text(.characterTitle(id))
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private var detailsSection: some View {
        Section(.characterDetailDetails) {
            detailRow(.characterDetailSpecies, value: character.map { Text($0.species) })
            detailRow(.characterDetailOrigin, value: character.map { Text($0.originName) })
            detailRow(
                .characterDetailAppearsIn,
                value: character.map { Text(.characterDetailEpisodeCount($0.episodeCount)) }
            )
            .accessibilityIdentifier("characterDetail.episodeCount")
        }
    }

    private func detailRow(
        _ title: LocalizedStringResource,
        value: Text?
    ) -> some View {
        LabeledContent {
            if let value {
                value.foregroundStyle(.primary)
            } else {
                Text(verbatim: "Placeholder").redacted(reason: .placeholder)
            }
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview {
    CharacterDetailContent(
        id: CharacterDetails.preview.id,
        character: .preview,
        portraitPhase: UIImage(data: RecordedResponses.portrait)?.cgImage.map(CharacterPortraitPhase.loaded) ?? .failed
    )
}
#endif
