import SwiftUI

struct CharacterRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: Int
    let character: CharacterDetails?
    let isUnavailable: Bool
    let portraits: CharacterListPortraits
    @ScaledMetric(relativeTo: .body) private var portraitSize = 52

    private enum Status {
        case loaded(CharacterDetails)
        case unavailable
        case loading
    }

    private var status: Status {
        if let character { .loaded(character) } else if isUnavailable { .unavailable } else { .loading }
    }

    private var isLoading: Bool {
        if case .loading = status { true } else { false }
    }

    var body: some View {
        // Tappable while loading: the ID is already known, and the detail screen resolves it itself.
        NavigationLink(value: CharacterRoute(id: id, character: character)) {
            label
        }
        .accessibilityIdentifier(isLoading ? "characterList.loading.\(id)" : "character.link.\(id)")
        .accessibilityValue(isLoading ? Text(.characterDetailLoading) : Text(verbatim: ""))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: character != nil)
    }

    private var label: some View {
        let size = min(portraitSize, 80)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return layout {
            Group {
                switch status {
                case .loaded(let character):
                    CharacterPortraitContent(
                        name: character.name, size: size, phase: portraits.phase(for: character.imageURL)
                    )
                case .unavailable:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.2)
                        .foregroundStyle(.orange)
                case .loading:
                    Image(systemName: "person.crop.square.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                switch status {
                case .loaded(let character):
                    Text(character.name)
                        .font(.headline)
                    idLine
                case .unavailable:
                    Text(.characterTitle(id))
                        .font(.headline)
                    Text(.characterListUnavailable)
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.7))
                case .loading:
                    Text(verbatim: "Character name")
                        .font(.headline)
                        .redacted(reason: .placeholder)
                        .accessibilityHidden(true)
                    idLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var idLine: some View {
        Text(.characterTitle(id))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.primary.opacity(0.7))
    }
}

#if DEBUG
#Preview("Loaded, loading and failed") {
    let portraits = CharacterListPortraits()
    NavigationStack {
        List {
            CharacterRow(id: 1, character: .preview, isUnavailable: false, portraits: portraits)
            CharacterRow(id: 2, character: nil, isUnavailable: false, portraits: portraits)
            CharacterRow(id: 3, character: nil, isUnavailable: true, portraits: portraits)
        }
        .task {
            await portraits.load(
                for: [.preview], using: AppDependencies.makePreviewPortraitLoader()
            )
        }
    }
}
#endif
