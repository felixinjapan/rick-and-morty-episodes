import Foundation
import Observation

@MainActor
@Observable
final class CharacterListViewModel {
    let portraits = CharacterListPortraits()
    private(set) var characters: [Int: CharacterDetails] = [:]
    private(set) var unavailableIDs: Set<Int> = []

    @ObservationIgnored private var hasSettled = false
    /// The character request that is running, if any.
    /// Others wait for it instead of asking for the same characters again.
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private var batchCount = 0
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

    /// The next chunk loads last, so a prefetch never holds up what is on screen.
    func loadCharacters(visibleIDs: Set<Int>) async {
        guard await settle(on: visibleIDs) else { return }
        let plan = planner.chunks(for: visibleIDs)
        await loadCharacters(in: plan.held, visibleIDs: visibleIDs)
        guard !Task.isCancelled else { return }
        let nearby = planner.nearbyIDs(for: visibleIDs, padding: 2).subtracting(visibleIDs)
        let portraitIDs = visibleIDs.sorted() + nearby.sorted()
        let visibleURLs = Set(visibleIDs.compactMap { characters[$0]?.imageURL })
        let charactersToLoad = portraitIDs.compactMap { characters[$0] }
        await portraits.load(
            for: charactersToLoad, protecting: visibleURLs, using: loadThumbnail
        )
        guard !Task.isCancelled else { return }
        await loadCharacters(in: plan.prefetch, visibleIDs: visibleIDs)
    }

    func hasFailedRows(among visibleIDs: Set<Int>) -> Bool {
        !unavailableIDs.isDisjoint(with: visibleIDs)
    }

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

    /// Returns whether to go on loading for these rows.
    /// SwiftUI cancels the call when the visible IDs change, so only the last viewport of a scroll
    /// gets past the sleep.
    private func settle(on visibleIDs: Set<Int>) async -> Bool {
        guard !Task.isCancelled else { return false }
        guard !visibleIDs.isEmpty else { return false }

        do {
            try await sleep(hasSettled ? .milliseconds(200) : .milliseconds(35))
        } catch {
            return false
        }
        guard !Task.isCancelled else { return false }
        hasSettled = true
        return true
    }

    private func loadCharacters(
        in chunks: [Range<Int>],
        visibleIDs: Set<Int>
    ) async {
        for chunk in chunks {
            await waitForInFlightBatch()
            guard !Task.isCancelled else { return }
            // A character that failed is tried again only while it is on screen.
            let missingIDs = planner.ids(in: chunk).filter {
                characters[$0] == nil && (visibleIDs.contains($0) || !unavailableIDs.contains($0))
            }
            guard !missingIDs.isEmpty else { continue }
            await load(missingIDs)
        }
    }

    private func load(_ missingIDs: [Int]) async {
        batchCount += 1
        let batchNumber = batchCount
        let batch = Task { [weak self, repository] in
            let loaded = await repository.characters(ids: missingIDs)
            guard let self else { return }
            characters.merge(loaded) { _, latest in latest }
            unavailableIDs.subtract(loaded.keys)
            unavailableIDs.formUnion(Set(missingIDs).subtracting(loaded.keys))
            // Only the newest batch may clear `inFlight`; an older one must not hide a running one.
            if batchCount == batchNumber { inFlight = nil }
        }
        inFlight = batch
        await batch.value
    }

    /// Loops because another caller may start a batch while this one is suspended.
    private func waitForInFlightBatch() async {
        while let batch = inFlight {
            await batch.value
            guard !Task.isCancelled else { return }
        }
    }
}
