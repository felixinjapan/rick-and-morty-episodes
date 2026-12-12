import Foundation
import Observation
import os

@MainActor
@Observable
final class CharacterDetailViewModel {
    enum State: Equatable {
        case loading
        case loaded(CharacterDetails)
        case failed(message: String)
    }

    let characterID: Int
    private(set) var state: State = .loading
    /// Not keyed by URL: a character's portrait URL doesn't change.
    private var portrait: CharacterPortraitPhase = .loading

    private let logger = Logger(category: "CharacterDetailViewModel")
    private let exportCharacter: ExportCharacter
    private let loadThumbnail: LoadThumbnail
    private let resolveCharacter: () async throws -> CharacterDetails

    init(
        characterID: Int,
        character: CharacterDetails? = nil,
        loadThumbnail: @escaping LoadThumbnail,
        exporter: @escaping ExportCharacter,
        resolveCharacter: @escaping () async throws -> CharacterDetails
    ) {
        self.characterID = characterID
        state = character.map(State.loaded) ?? .loading
        self.loadThumbnail = loadThumbnail
        exportCharacter = exporter
        self.resolveCharacter = resolveCharacter
    }

    var character: CharacterDetails? {
        if case .loaded(let character) = state { character } else { nil }
    }

    var portraitPhase: CharacterPortraitPhase {
        character?.imageURL == nil ? .failed : portrait
    }

    /// Shows the details passed in at once, then updates them from the server, because a new episode
    /// can change a character's status and episode count.
    /// If that fails, the details already shown stay.
    func load() async {
        if character == nil { state = .loading }
        do {
            state = .loaded(try await resolveCharacter())
        } catch is CancellationError {
            // The user left the screen; `.task` will reload if it appears again.
        } catch {
            if character == nil { state = .failed(message: error.userMessage) }
        }
    }

    func loadPortrait() async {
        guard let character, character.imageURL != nil else { return }
        if case .loaded = portrait { return }
        portrait = .loading
        // `nil` means the load was cancelled; `.task` starts it again if the screen reappears.
        guard let result = await loadThumbnail(character), !Task.isCancelled else { return }
        switch result {
        case .image(let image): portrait = .loaded(image)
        case .unavailable: portrait = .failed
        }
    }

    var exportFile: CharacterExportFile? {
        guard let character else { return nil }
        let exportCharacter = exportCharacter
        let logger = logger
        return CharacterExportFile(title: character.name) {
            do {
                return try exportCharacter(character)
            } catch {
                logger.error("Export failed: \(error.localizedDescription, privacy: .public)")
                throw error
            }
        }
    }
}
