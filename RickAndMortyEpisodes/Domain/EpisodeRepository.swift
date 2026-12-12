import Foundation

/// Load failures throw `RepositoryError`; cancellation propagates as `CancellationError`.
/// Saving is best effort: a returned snapshot may not have reached disk.
protocol EpisodeRepository: Sendable {
    /// The list as last saved, without asking the server.
    func loadCurrentSnapshot() async -> EpisodeSnapshot?

    /// Loads the page after the current list (page 1 if there is none), appends it, saves and
    /// returns the list.
    /// If a refresh or another page load changed the list meanwhile, the page is dropped and the
    /// newer list returned.
    /// If the page repeats an episode already loaded, the list is refreshed instead.
    func loadNextPage() async throws -> EpisodeSnapshot

    /// Asks the server whether each loaded page changed and saves the result.
    /// Unchanged pages keep their saved episodes, changed pages are replaced, and if episodes moved
    /// between pages the list restarts from page 1.
    /// On failure nothing is saved.
    /// Overlapping callers share one refresh, which is cancelled when any caller cancels.
    func refreshList() async throws -> EpisodeSnapshot
}
