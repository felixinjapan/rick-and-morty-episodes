import Foundation

protocol RickAndMortyAPI: Sendable {
    /// One page of episodes.
    func episodes(page: Int) async throws -> EpisodePage
    /// Like `episodes(page:)`, but returns `nil` if the page still has `revision` (HTTP 304), so an
    /// unchanged page costs no download.
    /// With a `nil` revision it always returns the page.
    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage?
    func character(id: Int) async throws -> CharacterDetails
    /// Several characters in one request; unknown IDs are left out.
    func characters(ids: [Int]) async throws -> [CharacterDetails]
    /// Throws if the response isn't an image.
    func portrait(from url: URL) async throws -> Data
}

extension RickAndMortyAPI {
    /// For sources without revisions, such as the stub feeds: every page is returned in full.
    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        try await episodes(page: page)
    }
}
