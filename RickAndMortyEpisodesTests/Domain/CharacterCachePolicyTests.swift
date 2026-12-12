import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("Character cache policy")
struct CharacterCachePolicyTests {
    private let policy = CharacterCachePolicy(maxAge: 3600)
    private let savedAt = Date(timeIntervalSince1970: 1_000_000)

    @Test("Details are fresh until they reach the maximum age", arguments: [
        (0.0, true), (3599, true), (3600, false), (7200, false),
    ])
    func age(
        elapsed: TimeInterval,
        expected: Bool
    ) {
        #expect(policy.isFresh(savedAt: savedAt, now: savedAt.addingTimeInterval(elapsed)) == expected)
    }
}
