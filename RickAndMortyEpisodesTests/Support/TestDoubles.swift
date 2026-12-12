import Foundation
@testable import RickAndMortyEpisodes

actor StubAPI: RickAndMortyAPI {
    private var pages: [Int: Result<EpisodePage, any Error>]
    private var characters: [Int: Result<CharacterDetails, any Error>]
    private let portraits: [URL: Result<Data, any Error>]
    private var pageGates: [Int: Gate] = [:]
    /// Pages without a revision behave like a source that has none: always returned in full.
    private var revisions: [Int: String] = [:]
    private(set) var requestedPages: [Int] = []
    private(set) var sentRevisions: [String?] = []
    private(set) var requestedCharacters: [Int] = []
    private(set) var requestedCharacterBatches: [[Int]] = []
    private(set) var requestedPortraits: [URL] = []

    init(
        pages: [Int: Result<EpisodePage, any Error>] = [:],
        characters: [Int: Result<CharacterDetails, any Error>] = [:],
        portraits: [URL: Result<Data, any Error>] = [:]
    ) {
        self.pages = pages
        self.characters = characters
        self.portraits = portraits
    }

    func setPage(
        _ page: Int,
        _ result: Result<EpisodePage, any Error>
    ) {
        pages[page] = result
    }

    func setCharacter(
        _ id: Int,
        _ result: Result<CharacterDetails, any Error>
    ) {
        characters[id] = result
    }

    func holdPage(
        _ page: Int,
        until gate: Gate?
    ) {
        pageGates[page] = gate
    }

    func setRevision(
        _ revision: String?,
        forPage page: Int
    ) {
        revisions[page] = revision
    }

    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        requestedPages.append(page)
        sentRevisions.append(revision)
        if let gate = pageGates[page] {
            await gate.wait()
        }
        try Task.checkCancellation()
        guard let result = pages[page] else { throw APIError.http(statusCode: 404) }
        let loaded = try result.get()
        let current = revisions[page]
        if let revision, revision == current { return nil }
        return EpisodePage(
            episodes: loaded.episodes, hasNextPage: loaded.hasNextPage, totalCount: loaded.totalCount, revision: current
        )
    }

    func character(id: Int) async throws -> CharacterDetails {
        requestedCharacters.append(id)
        guard let result = characters[id] else { throw APIError.http(statusCode: 404) }
        return try result.get()
    }

    func characters(ids: [Int]) async throws -> [CharacterDetails] {
        requestedCharacterBatches.append(ids)
        return try ids.compactMap { try characters[$0]?.get() }
    }

    func portrait(from url: URL) async throws -> Data {
        requestedPortraits.append(url)
        guard let result = portraits[url] else { throw APIError.http(statusCode: 404) }
        return try result.get()
    }
}

actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

extension SwiftDataStore {
    func save(_ character: StoredCharacter) throws {
        try save([character])
    }

    func loadCharacter(id: Int) throws -> StoredCharacter? {
        try loadCharacters(ids: [id])[id]
    }

    static func makeTemporaryDirectory() -> URL {
        TemporaryTestDirectory.current.appending(path: "\(UUID().uuidString)/database")
    }

    static func makeTemporary() -> SwiftDataStore {
        SwiftDataStore(directory: makeTemporaryDirectory())
    }

    static func makeTemporary(containing snapshot: EpisodeSnapshot) async throws -> SwiftDataStore {
        let store = makeTemporary()
        try await store.save(snapshot)
        return store
    }

    static func makeDamaged() throws -> SwiftDataStore {
        let directory = makeTemporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(String(repeating: "not a database ", count: 100).utf8)
            .write(to: directory.appending(path: fileName))
        return SwiftDataStore(directory: directory)
    }

    static func makeUnwritable() throws -> SwiftDataStore {
        try SwiftDataStore(directory: makeTemporaryBlockingFile().appending(path: "database"))
    }
}

extension PortraitStore {
    static func makeTemporary() -> PortraitStore {
        PortraitStore(directory: TemporaryTestDirectory.current.appending(path: "\(UUID().uuidString)/portraits"))
    }

    static func makeUnwritable() throws -> PortraitStore {
        try PortraitStore(directory: makeTemporaryBlockingFile().appending(path: "portraits"))
    }
}

func makeTemporaryBlockingFile() throws -> URL {
    let url = TemporaryTestDirectory.current.appending(path: UUID().uuidString)
    try Data().write(to: url)
    return url
}

extension DefaultCharacterRepository {
    static func makeTemporary(
        api: any RickAndMortyAPI,
        store: SwiftDataStore = .makeTemporary(),
        maxAge: TimeInterval = 3600,
        now: @escaping @Sendable () -> Date = { fixedDate }
    ) -> DefaultCharacterRepository {
        DefaultCharacterRepository(
            api: api,
            store: store,
            policy: CharacterCachePolicy(maxAge: maxAge),
            now: now
        )
    }
}

extension DefaultPortraitRepository {
    static func makeTemporary(
        api: any RickAndMortyAPI,
        store: PortraitStore = .makeTemporary()
    ) -> DefaultPortraitRepository {
        DefaultPortraitRepository(api: api, store: store)
    }
}

extension Episode {
    static func make(id: Int) -> Episode {
        Episode(
            id: id,
            name: "Episode \(id)",
            airDate: Date(timeIntervalSince1970: 1_385_942_400),
            code: "S01E\(id)",
            characterIDs: [1, 2]
        )
    }
}

extension EpisodePage {
    /// `totalCount` is the three-page catalogue of `makeThreePageAPI`.
    static func make(
        ids: ClosedRange<Int>,
        hasNextPage: Bool,
        totalCount: Int = 45
    ) -> EpisodePage {
        EpisodePage(episodes: ids.map(Episode.make), hasNextPage: hasNextPage, totalCount: totalCount)
    }
}

extension CharacterDetails {
    static let rick = CharacterDetails(
        id: 1,
        name: "Rick Sanchez",
        status: .alive,
        species: "Human",
        originName: "Earth (C-137)",
        episodeCount: 51,
        imageURL: URL(string: "https://rickandmortyapi.com/api/character/avatar/1.jpeg")
    )

    /// Rick after an episode he dies in.
    static let deadRick = CharacterDetails(
        id: 1,
        name: "Rick Sanchez",
        status: .dead,
        species: "Human",
        originName: "Earth (C-137)",
        episodeCount: 52,
        imageURL: rick.imageURL
    )

    static let morty = CharacterDetails(
        id: 2,
        name: "Morty Smith",
        status: .alive,
        species: "Human",
        originName: "Earth (C-137)",
        episodeCount: 1,
        imageURL: nil
    )
}

let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

func makeThreePageAPI() -> StubAPI {
    StubAPI(pages: [
        1: .success(.make(ids: 1...20, hasNextPage: true)),
        2: .success(.make(ids: 21...40, hasNextPage: true)),
        3: .success(.make(ids: 41...45, hasNextPage: false)),
    ])
}

func makeRevisionedThreePageAPI() async -> StubAPI {
    let api = makeThreePageAPI()
    for page in 1...3 {
        await api.setRevision("p\(page)-v1", forPage: page)
    }
    return api
}
