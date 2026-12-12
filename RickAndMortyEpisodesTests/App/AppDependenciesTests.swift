import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("App dependencies", TemporaryTestDirectory())
struct AppDependenciesTests {
    @Test("The pagination demo loads stub episodes and a large character list without UI test flags")
    func paginationDemoFeed() async throws {
        let demo = try #require(UITestEnvironment(arguments: ["-paginationDemo"]))
        let uiTest = try #require(
            UITestEnvironment(arguments: ["-uiTesting", "-delayedEpisodeFeed", "-endlessCharacters"])
        )
        #expect(demo.cacheDirectory != uiTest.cacheDirectory)

        let first = try await demo.api.episodes(page: 1)
        let second = try await demo.api.episodes(page: 2)
        let characterIDs = try #require(first.episodes.first).characterIDs
        #expect(first.episodes.map(\.id) == Array(1...12))
        #expect(second.episodes.map(\.id) == Array(13...24))
        #expect(first.hasNextPage)
        #expect(characterIDs.count == 10_000)
        let characters = try await demo.api.characters(ids: Array(characterIDs[20..<23]))
        #expect(characters.map(\.id) == [21, 22, 23])
    }
}
