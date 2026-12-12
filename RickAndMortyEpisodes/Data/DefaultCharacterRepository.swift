import Foundation
import os

/// Details expire by age.
/// Failed fetches fall back to saved details, except for not-found responses and cancellation.
actor DefaultCharacterRepository: CharacterRepository {
    private let api: any RickAndMortyAPI
    private let store: SwiftDataStore
    private let policy: CharacterCachePolicy
    private let now: @Sendable () -> Date
    private let logger = Logger(category: "DefaultCharacterRepository")
    private var cache: [Int: StoredCharacter] = [:]

    init(
        api: any RickAndMortyAPI,
        store: SwiftDataStore,
        policy: CharacterCachePolicy,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.api = api
        self.store = store
        self.policy = policy
        self.now = now
    }

    /// Returns the saved character if it is fresh, otherwise downloads it.
    func character(id: Int) async throws -> CharacterDetails {
        let saved = await savedCharacter(id: id)
        if let saved, isFresh(saved) {
            return saved.details
        }

        do {
            let details = try await translatingErrors(logger: logger) { try await api.character(id: id) }
            await save([details])
            return details
        } catch let error as RepositoryError where error != .notFound {
            guard let saved else { throw error }
            logger.info("Serving saved character \(id) after: \(String(describing: error), privacy: .public)")
            return saved.details
        }
    }

    /// Returns the characters, downloading only the missing or out of date ones, in one request.
    func characters(ids: [Int]) async -> [Int: CharacterDetails] {
        guard !ids.isEmpty else { return [:] }
        let sortedIDs = Set(ids).sorted()
        let saved = await savedCharacters(ids: sortedIDs)
        guard !Task.isCancelled else { return [:] }
        let (fresh, stale, idsToFetch) = partition(sortedIDs, saved: saved)
        guard !idsToFetch.isEmpty else { return fresh }

        var available = fresh
        do {
            try Task.checkCancellation()
            let fetched = try await translatingErrors(logger: logger) {
                try await api.characters(ids: idsToFetch)
            }
            logger.debug("Character batch downloaded \(fetched.count) records")
            let requested = Set(idsToFetch)
            let received = fetched.filter { requested.contains($0.id) }
            for details in received { available[details.id] = details }
            await save(received)
        } catch let error as RepositoryError where error != .notFound {
            available.merge(stale) { fresh, _ in fresh }
        } catch {
            // Cancellation and not-found responses leave only the fresh cached details.
        }
        return available
    }

    /// Splits the IDs into fresh, out of date, and the ones to fetch (missing or out of date).
    private func partition(
        _ ids: [Int],
        saved: [Int: StoredCharacter]
    ) -> (fresh: [Int: CharacterDetails], stale: [Int: CharacterDetails], toFetch: [Int]) {
        var fresh: [Int: CharacterDetails] = [:]
        var stale: [Int: CharacterDetails] = [:]
        var toFetch: [Int] = []
        for id in ids {
            if let saved = saved[id] {
                if isFresh(saved) {
                    fresh[id] = saved.details
                    continue
                }
                stale[id] = saved.details
            }
            toFetch.append(id)
        }
        return (fresh, stale, toFetch)
    }

    private func isFresh(_ saved: StoredCharacter) -> Bool {
        policy.isFresh(savedAt: saved.savedAt, now: now())
    }

    private func savedCharacter(id: Int) async -> StoredCharacter? {
        await savedCharacters(ids: [id])[id]
    }

    /// Looks in memory first, then in the database.
    private func savedCharacters(ids: [Int]) async -> [Int: StoredCharacter] {
        var saved: [Int: StoredCharacter] = [:]
        var uncached: [Int] = []
        for id in ids {
            if let cached = cache[id] { saved[id] = cached } else { uncached.append(id) }
        }
        guard !uncached.isEmpty else { return saved }
        do {
            for (id, loaded) in try await store.loadCharacters(ids: uncached) {
                cache[id] = loaded
                saved[id] = loaded
            }
        } catch {
            logger.error("Failed to read saved characters: \(error.localizedDescription, privacy: .public)")
        }
        return saved
    }

    /// A failed save only costs offline availability, so it is logged, not shown to the user.
    private func save(_ characters: [CharacterDetails]) async {
        guard !characters.isEmpty else { return }
        let stored = characters.map { StoredCharacter(details: $0, savedAt: now()) }
        for character in stored { cache[character.details.id] = character }
        do {
            try await store.save(stored)
        } catch {
            logger.error("Failed to save \(stored.count) characters: \(error.localizedDescription, privacy: .public)")
        }
    }
}
