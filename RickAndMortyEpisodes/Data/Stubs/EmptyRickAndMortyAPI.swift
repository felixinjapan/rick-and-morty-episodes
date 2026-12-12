#if DEBUG
import Foundation

struct EmptyRickAndMortyAPI: RickAndMortyAPI {
    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        EpisodePage(episodes: [], hasNextPage: false, totalCount: 0)
    }
    func character(id: Int) async throws -> CharacterDetails { throw APIError.http(statusCode: 404) }
    func characters(ids: [Int]) async throws -> [CharacterDetails] { [] }
    func portrait(from url: URL) async throws -> Data { throw APIError.http(statusCode: 404) }
}
#endif
