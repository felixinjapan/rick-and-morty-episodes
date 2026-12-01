import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("App dependencies", TemporaryTestDirectory())
struct AppDependenciesTests {
    @Test("The pagination demo loads stub episodes and a large cast without UI test flags")
    func paginationDemoFeed() async throws {
        let demo = try #require(UITestEnvironment(arguments: ["-paginationDemo"]))
        let uiTest = try #require(UITestEnvironment(arguments: ["-uiTesting", "-delayedEpisodeFeed", "-endlessCharacters"]))
        #expect(demo.cacheDirectory != uiTest.cacheDirectory)

        let first = try await demo.api.episodes(page: 1)
        let second = try await demo.api.episodes(page: 2)
        let cast = try #require(first.episodes.first).characterIDs
        #expect(first.episodes.map(\.id) == Array(1...12))
        #expect(second.episodes.map(\.id) == Array(13...24))
        #expect(first.hasNextPage)
        #expect(cast.count == 10_000)
        let characters = try await demo.api.characters(ids: Array(cast[20..<23]))
        #expect(characters.map(\.id) == [21, 22, 23])
    }

    @Test("Saved character details are fetched again once an episode refresh finds a bigger catalogue")
    func characterDetailsFollowEpisodeCatalogue() async throws {
        let api = makeThreePageAPI()
        await api.setCharacter(1, .success(.rick))
        let repositories = AppDependencies.makeRepositories(
            api: api, cacheDirectory: TemporaryTestDirectory.current.appending(path: UUID().uuidString), characterMaxAge: 3600
        )
        _ = try await repositories.episodes.loadNextPage()
        _ = try await repositories.characters.character(id: 1)
        _ = try await repositories.characters.character(id: 1)
        #expect(await api.requestedCharacters == [1])

        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        _ = try await repositories.episodes.refreshList()
        _ = try await repositories.characters.character(id: 1)

        #expect(await api.requestedCharacters == [1, 1])
    }
}
