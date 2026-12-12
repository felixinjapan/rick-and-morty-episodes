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
                episodes: try rows(CachedEpisode.self, in: context).map(\.value),
                nextPage: list.nextPage,
                totalCount: list.totalCount,
                refreshedAt: list.refreshedAt,
                pages: try rows(CachedPage.self, in: context).map(\.value)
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
            try replace(CachedEpisode.self, with: snapshot.episodes, in: context)
            try replace(CachedPage.self, with: snapshot.pages, in: context)
            try context.save()
        }
    }

    /// The saved characters among `ids`, keyed by ID.
    func loadCharacters(ids: [Int]) throws -> [Int: StoredCharacter] {
        try withContext { context in
            try records(ids: ids, in: context).mapValues { $0.toDomain() }
        }
    }

    /// The last of a repeated ID wins.
    func save(_ characters: [StoredCharacter]) throws {
        let latest = Dictionary(characters.map { ($0.details.id, $0) }, uniquingKeysWith: { _, last in last })
        try withContext { context in
            let saved = try records(ids: Array(latest.keys), in: context)
            for (id, character) in latest {
                if let record = saved[id] {
                    record.update(character)
                } else {
                    context.insert(CachedCharacter(character))
                }
            }
            try context.save()
        }
    }

    /// All rows of one kind, in list order.
    private func rows<Record: PositionedRecord>(
        _: Record.Type,
        in context: ModelContext
    ) throws -> [Record] {
        // Sorted here: a `SortDescriptor` can't use a key path through a protocol.
        try context.fetch(FetchDescriptor<Record>()).sorted { $0.position < $1.position }
    }

    /// Compares row by row: updates the ones that changed, adds new ones and deletes leftovers.
    private func replace<Record: PositionedRecord>(
        _ type: Record.Type,
        with values: [Record.Value],
        in context: ModelContext
    ) throws {
        let saved = try rows(type, in: context)
        for (record, value) in zip(saved, values) where record.value != value {
            record.update(value)
        }
        for (position, value) in values.enumerated().dropFirst(saved.count) {
            context.insert(Record(value, position: position))
        }
        for record in saved.dropFirst(values.count) {
            context.delete(record)
        }
    }

    /// The database rows for these characters, keyed by ID.
    private func records(
        ids: [Int],
        in context: ModelContext
    ) throws -> [Int: CachedCharacter] {
        let descriptor = FetchDescriptor<CachedCharacter>(
            predicate: #Predicate { ids.contains($0.characterID) }
        )
        var records: [Int: CachedCharacter] = [:]
        for record in try context.fetch(descriptor) {
            records[record.characterID] = record
        }
        return records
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

    /// The data can be downloaded again, so a database that is damaged or can't be migrated is replaced.
    /// One that can't even be read, as before the first unlock, is kept.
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
            CachedEpisodeSnapshot.self, CachedEpisode.self, CachedPage.self, CachedCharacter.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        )
    }
}
