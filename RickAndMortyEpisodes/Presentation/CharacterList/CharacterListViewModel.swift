import Foundation
import Observation

@MainActor
@Observable
final class CharacterListViewModel {
    let portraits = CharacterListPortraits()
    private(set) var characters: [Int: CharacterDetails] = [:]
    private(set) var unavailableIDs: Set<Int> = []

    private var hasSettled = false
    /// The character request that is running, if any.
    /// Others wait for it instead of asking for the same characters again.
    private var inFlight: Task<Void, Never>?
    private let planner: CharacterChunkPlanner
    private let repository: any CharacterRepository
    private let loadThumbnail: LoadThumbnail
    private let sleep: @Sendable (Duration) async throws -> Void

    init(
        characterIDs: [Int] = [],
        repository: any CharacterRepository,
        loadThumbnail: @escaping LoadThumbnail,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        planner = CharacterChunkPlanner(characterIDs: characterIDs)
        self.repository = repository
        self.loadThumbnail = loadThumbnail
        self.sleep = sleep
    }

    /// Loads the characters on screen, then their portraits, then the next chunk.
    /// The next chunk loads last, so what is on screen comes first.
    /// A prefetch already sent still finishes, so a jump to another chunk can wait for one request.
    func loadCharacters(visibleIDs: Set<Int>) async {
        guard !visibleIDs.isEmpty, await settle() else { return }
        let plan = planner.chunks(for: visibleIDs)
        await loadCharacters(in: plan.visible)
        guard !Task.isCancelled else { return }
        let nearby = planner.nearbyIDs(for: visibleIDs, padding: 2).subtracting(visibleIDs)
        let portraitIDs = visibleIDs.sorted() + nearby.sorted()
        let visibleURLs = Set(visibleIDs.compactMap { characters[$0]?.imageURL })
        let charactersToLoad = portraitIDs.compactMap { characters[$0] }
        await portraits.load(
            for: charactersToLoad, protecting: visibleURLs, using: loadThumbnail
        )
        guard !Task.isCancelled, let nextChunk = plan.prefetch else { return }
        await loadCharacters(in: [nextChunk])
    }

    /// Whether any character on screen failed to load, which shows the Retry bar.
    func hasFailedRows(among visibleIDs: Set<Int>) -> Bool {
        !unavailableIDs.isDisjoint(with: visibleIDs)
    }

    /// Forgets past failures, so Retry can request those characters again.
    func clearFailures() {
        unavailableIDs.removeAll()
    }

    /// Returns one character for the detail screen, even if its row has not loaded.
    /// Uses what the list already has or is loading before asking the repository.
    func character(id: Int) async throws -> CharacterDetails {
        if let character = characters[id] { return character }
        await waitForInFlightBatch()
        try Task.checkCancellation()
        if let character = characters[id] { return character }
        let character = try await repository.character(id: id)
        characters[id] = character
        unavailableIDs.remove(id)
        return character
    }

    /// Waits for scrolling to stop, and returns whether to go on loading.
    /// SwiftUI cancels the call when the visible IDs change, so only the last viewport of a scroll
    /// gets past the sleep.
    private func settle() async -> Bool {
        try? await sleep(hasSettled ? .milliseconds(200) : .milliseconds(35))
        guard !Task.isCancelled else { return false }
        hasSettled = true
        return true
    }

    /// Requests the characters still missing from each chunk, one chunk at a time.
    private func loadCharacters(in chunks: [Range<Int>]) async {
        for chunk in chunks {
            await waitForInFlightBatch()
            guard !Task.isCancelled else { return }
            let missingIDs = planner.ids(in: chunk).filter(needsLoad)
            guard !missingIDs.isEmpty else { continue }
            await load(missingIDs)
        }
    }

    /// Whether to request a character: one that failed waits for Retry.
    private func needsLoad(_ id: Int) -> Bool {
        characters[id] == nil && !unavailableIDs.contains(id)
    }

    /// Sends one request, stores the results and marks the characters that did not come back.
    private func load(_ missingIDs: [Int]) async {
        let batch = Task {
            let loaded = await repository.characters(ids: missingIDs)
            characters.merge(loaded) { _, latest in latest }
            unavailableIDs.formUnion(Set(missingIDs).subtracting(loaded.keys))
            inFlight = nil
        }
        inFlight = batch
        await batch.value
    }

    /// Every load waits here first, so only one batch runs at a time.
    /// Loops because another caller may start a batch while this one is suspended.
    private func waitForInFlightBatch() async {
        while let batch = inFlight {
            await batch.value
            guard !Task.isCancelled else { return }
        }
    }
}
