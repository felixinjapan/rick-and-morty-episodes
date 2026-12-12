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
        if let saved, isFresh(saved, at: now()) {
            return saved.details
        }

        do {
            let details = try await translatingErrors(logger: logger) {
                let details = try await api.character(id: id)
                guard details.id == id else { throw APIError.decoding }
                return details
            }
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
        let currentDate = now()
        let fresh = saved.filter { isFresh($0.value, at: currentDate) }.mapValues(\.details)
        let idsToFetch = sortedIDs.filter { fresh[$0] == nil }
        guard !idsToFetch.isEmpty else { return fresh }

        do {
            let fetched = try await translatingErrors(logger: logger) {
                try await api.characters(ids: idsToFetch)
            }
            logger.debug("Character batch downloaded \(fetched.count) records")
            let requested = Set(idsToFetch)
            let received = fetched.filter { requested.contains($0.id) }
            await save(received)
            return fresh.merging(received.map { ($0.id, $0) }) { _, new in new }
        } catch let error as RepositoryError where error != .notFound {
            // Out of date details are better than none.
            return saved.mapValues(\.details)
        } catch {
            // Cancellation and not-found responses leave only the fresh cached details.
            return fresh
        }
    }

    private func isFresh(
        _ saved: StoredCharacter,
        at date: Date
    ) -> Bool {
        policy.isFresh(savedAt: saved.savedAt, now: date)
    }

    private func savedCharacter(id: Int) async -> StoredCharacter? {
        await savedCharacters(ids: [id])[id]
    }

    /// Looks in memory first, then in the database.
    private func savedCharacters(ids: [Int]) async -> [Int: StoredCharacter] {
        let uncached = ids.filter { cache[$0] == nil }
        if !uncached.isEmpty {
            do {
                let loaded = try await store.loadCharacters(ids: uncached)
                // A download may have filled the cache during the read, and it is newer.
                cache.merge(loaded) { cached, _ in cached }
            } catch {
                logger.error("Failed to read saved characters: \(error.localizedDescription, privacy: .public)")
            }
        }
        return ids.reduce(into: [:]) { saved, id in saved[id] = cache[id] }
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
