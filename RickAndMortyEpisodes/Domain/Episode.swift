import Foundation

struct Episode: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    /// The day it first aired (midnight GMT), or `nil` if the API's value was missing or unreadable.
    let airDate: Date?
    let code: String
    let characterIDs: [Int]

    init(
        id: Int,
        name: String,
        airDate: Date?,
        code: String,
        characterIDs: [Int]
    ) {
        self.id = id
        self.name = name
        self.airDate = airDate
        self.code = code
        var seen: Set<Int> = []
        self.characterIDs = characterIDs.filter { $0 > 0 && seen.insert($0).inserted }
    }
}

#if DEBUG
extension Episode {
    /// Sample data for SwiftUI previews.
    static let preview = Episode(
        id: 1,
        name: "Pilot",
        airDate: Date(timeIntervalSince1970: 1_385_942_400),
        code: "S01E01",
        characterIDs: [1, 2, 35]
    )
}
#endif
