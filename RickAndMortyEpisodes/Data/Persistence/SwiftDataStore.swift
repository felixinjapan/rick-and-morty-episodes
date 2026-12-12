import Foundation
import os
import SwiftData

/// The offline copy of the episode list and character details, in one SwiftData database.
///
/// A plain actor rather than `@ModelActor`, which needs its container up front: here the database
/// opens on first use, off the main thread, and a failure is thrown to the caller.
actor SwiftDataStore {
    static let fileName = "cache.store"

    /// Holds only the database, so it can be excluded from backup and replaced as a whole.
    private let directory: URL
    private var openedContainer: ModelContainer?
    private let logger = Logger(category: "SwiftDataStore")

    init(directory: URL) {
        self.directory = directory
    }

    /// The saved episode list, or `nil` if there is none.
    func loadEpisodes() throws -> EpisodeSnapshot? {
        try withContext { context in
            guard let list = try context.fetch(FetchDescriptor<CachedEpisodeSnapshot>()).first else { return nil }
            return EpisodeSnapshot(
                episodes: try episodeRows(in: context).map(\.value),
                nextPage: list.nextPage,
                totalCount: list.totalCount,
                refreshedAt: list.refreshedAt,
                pages: list.pages
            )
        }
    }

    /// Replaces the saved list in one transaction.
    /// Only rows that differ are written, so appending a page doesn't rewrite the pages before it.
    func save(_ snapshot: EpisodeSnapshot) throws {
        try withContext { context in
            if let list = try context.fetch(FetchDescriptor<CachedEpisodeSnapshot>()).first {
                list.update(snapshot)
            } else {
                context.insert(CachedEpisodeSnapshot(snapshot))
            }
            try updateEpisodeRows(to: snapshot.episodes, in: context)
            try context.save()
        }
    }

    /// The saved characters among `ids`, keyed by ID.
    func loadCharacters(ids: [Int]) throws -> [Int: StoredCharacter] {
        try withContext { context in
            let descriptor = FetchDescriptor<CachedCharacter>(
                predicate: #Predicate { ids.contains($0.characterID) }
            )
            let saved = try context.fetch(descriptor)
            return Dictionary(uniqueKeysWithValues: saved.map { ($0.characterID, $0.toDomain()) })
        }
    }

    /// The last of a repeated ID wins.
    func save(_ characters: [StoredCharacter]) throws {
        let latest = Dictionary(characters.map { ($0.details.id, $0) }, uniquingKeysWith: { _, last in last })
        try withContext { context in
            for character in latest.values { context.insert(CachedCharacter(character)) }
            try context.save()
        }
    }

    private func episodeRows(in context: ModelContext) throws -> [CachedEpisode] {
        try context.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.position)]))
    }

    /// Compares row by row: updates the ones that changed, adds new ones and deletes leftovers.
    private func updateEpisodeRows(
        to episodes: [Episode],
        in context: ModelContext
    ) throws {
        let saved = try episodeRows(in: context)
        for (row, episode) in zip(saved, episodes) where row.value != episode {
            row.update(episode)
        }
        for (position, episode) in episodes.enumerated().dropFirst(saved.count) {
            context.insert(CachedEpisode(episode, position: position))
        }
        for row in saved.dropFirst(episodes.count) {
            context.delete(row)
        }
    }

    /// A new context for each call, so no model object leaves the actor and a failed save leaves
    /// nothing pending.
    private func withContext<Value>(_ body: (ModelContext) throws -> Value) throws -> Value {
        let context = try ModelContext(container())
        // Model objects don't keep their context alive.
        return try withExtendedLifetime(context) { try body(context) }
    }

    /// Opens the database on first use and keeps it open.
    private func container() throws -> ModelContainer {
        if let openedContainer { return openedContainer }
        let container = try openContainer()
        openedContainer = container
        return container
    }

    /// Opens the database. If it won't open, replaces it with an empty one, since the data can be downloaded again.
    /// SwiftData's error doesn't say why it failed, so any readable file that won't open is replaced.
    private func openContainer() throws -> ModelContainer {
        try CacheFiles.prepareDirectory(directory)
        let url = directory.appending(path: Self.fileName)
        do {
            return try makeContainer(at: url)
        } catch {
            guard (try? Data(contentsOf: url, options: .mappedIfSafe)) != nil else { throw error }
            logger.error("Replacing a database that won't open: \(error.localizedDescription, privacy: .public)")
            try FileManager.default.removeItem(at: directory)
            try CacheFiles.prepareDirectory(directory)
            return try makeContainer(at: url)
        }
    }

    private func makeContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([
            CachedEpisodeSnapshot.self, CachedEpisode.self, CachedCharacter.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        )
    }
}
