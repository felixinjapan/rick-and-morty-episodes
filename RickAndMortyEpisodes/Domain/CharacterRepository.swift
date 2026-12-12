import Foundation

/// Load failures throw `RepositoryError`; cancellation propagates as `CancellationError`.
protocol CharacterRepository: Sendable {
    /// Asks the server for one character's current details; saved details are used if that fails.
    func character(id: Int) async throws -> CharacterDetails

    /// Returns available details keyed by ID, from saved details if they are fresh.
    /// Unavailable characters can still be opened by ID.
    func characters(ids: [Int]) async -> [Int: CharacterDetails]
}
