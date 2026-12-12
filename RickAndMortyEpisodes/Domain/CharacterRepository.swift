import Foundation

/// Load failures throw `RepositoryError`; cancellation propagates as `CancellationError`.
protocol CharacterRepository: Sendable {
    /// Returns one character, from saved details if they are fresh.
    func character(id: Int) async throws -> CharacterDetails

    /// Returns available details keyed by ID. Unavailable characters can still be opened by ID.
    func characters(ids: [Int]) async -> [Int: CharacterDetails]
}
