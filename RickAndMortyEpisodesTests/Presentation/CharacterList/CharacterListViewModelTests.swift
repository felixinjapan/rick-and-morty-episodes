import Foundation
import Testing
@testable import RickAndMortyEpisodes

@MainActor
@Suite("Character list loading")
struct CharacterListViewModelTests {
    @Test("A failed portrait shows its placeholder and is not asked for again before the retry delay")
    func portraitFailures() async throws {
        let url = try #require(URL(string: "https://example.com/portrait.png"))
        let repository = CharacterBatchRecorder(portraitURL: url, firstPortraitError: .serverUnavailable)
        let viewModel = makeViewModel(characterIDs: [1], repository: repository)

        await viewModel.loadCharacters(visibleIDs: [1])
        await viewModel.loadCharacters(visibleIDs: [1])

        #expect(await repository.portraitRequests == [url])
        guard case .failed = viewModel.portraits.phase(for: url) else {
            Issue.record("Expected the failed portrait to show its placeholder")
            return
        }
    }

    @Test("Recreated rows can reuse the same portrait from the cache")
    func reusesCachedPortrait() async throws {
        let url = try #require(URL(string: "https://example.com/portrait.png"))
        let otherURL = try #require(URL(string: "https://example.com/replacement.png"))
        let repository = CharacterBatchRecorder(portraitURL: url)
        let viewModel = makeViewModel(characterIDs: [1, 2], repository: repository)

        await viewModel.loadCharacters(visibleIDs: [1, 2])
        await viewModel.loadCharacters(visibleIDs: [])
        await viewModel.loadCharacters(visibleIDs: [1])

        #expect(await repository.portraitRequests == [url])
        guard case .loaded = viewModel.portraits.phase(for: url),
              case .loading = viewModel.portraits.phase(for: otherURL) else {
            Issue.record("Expected the loaded portrait to stay available by URL")
            return
        }
    }

    @Test("Character IDs keep their original order and discard duplicates and invalid IDs")
    func normalizesCharacterIDs() {
        let episode = Episode(id: 1, name: "Episode", airDate: nil, code: "", characterIDs: [3, 0, 1, -1, 3, 2, 1])
        #expect(episode.characterIDs == [3, 1, 2])
    }

    @Test("The first 40 load, and the next 40 follow on their own")
    func firstChunkThenSecond() async {
        let repository = CharacterBatchRecorder()
        let viewModel = makeViewModel(characterIDs: Array(1...300), repository: repository)

        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])

        #expect(await repository.requests == [Array(1...40), Array(41...80)])
        #expect(Set(viewModel.characters.keys) == Set(1...80))
    }

    @Test("Visible portraits load before the prefetch chunk is requested", .timeLimit(.minutes(1)))
    func portraitsBeforePrefetch() async throws {
        let url = try #require(URL(string: "https://example.com/portrait.png"))
        let gate = Gate()
        let repository = CharacterBatchRecorder(secondBatchGate: gate, portraitURL: url)
        let viewModel = makeViewModel(characterIDs: Array(1...300), repository: repository)
        let loading = Task { await viewModel.loadCharacters(visibleIDs: [1, 2, 3]) }

        while await repository.requests.count < 2 { await Task.yield() }

        #expect(await repository.portraitRequests == [url])
        #expect(Set(viewModel.characters.keys) == Set(1...40))
        await gate.open()
        await loading.value
        #expect(Set(viewModel.characters.keys) == Set(1...80))
    }

    @Test("A short list is complete after one request")
    func shortList() async {
        let repository = CharacterBatchRecorder()
        let viewModel = makeViewModel(characterIDs: Array(1...15), repository: repository)

        await viewModel.loadCharacters(visibleIDs: [1, 2])
        await viewModel.loadCharacters(visibleIDs: [14, 15])

        #expect(await repository.requests == [Array(1...15)])
    }

    @Test("Reaching a prefetched chunk requests the one after it, not before")
    func prefetchesNextChunk() async {
        let repository = CharacterBatchRecorder()
        let viewModel = makeViewModel(characterIDs: Array(1...400), repository: repository)
        await viewModel.loadCharacters(visibleIDs: [1])

        await viewModel.loadCharacters(visibleIDs: [40])
        #expect(await repository.requests == [Array(1...40), Array(41...80)])

        await viewModel.loadCharacters(visibleIDs: [41])
        #expect(await repository.requests == [Array(1...40), Array(41...80), Array(81...120)])
    }

    @Test("A far jump loads the chunk around the destination, not the chunks in between")
    func distantViewports() async {
        let repository = CharacterBatchRecorder()
        let viewModel = makeViewModel(characterIDs: Array(1...10_000), repository: repository)

        await viewModel.loadCharacters(visibleIDs: [])
        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])
        await viewModel.loadCharacters(visibleIDs: [5_001, 5_002, 5_003])
        await viewModel.loadCharacters(visibleIDs: [5_046, 5_047, 5_048])
        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])

        #expect(await repository.requests == [
            Array(1...40), Array(41...80), Array(5_001...5_040), Array(5_041...5_080), Array(5_081...5_120),
        ])
        #expect(viewModel.characters.count == 200)
    }

    @Test("Opening a character from the list reuses loaded details and saves a fallback lookup")
    func opensCharacterFromList() async throws {
        let repository = CharacterBatchRecorder()
        let viewModel = makeViewModel(characterIDs: Array(1...300), repository: repository)
        await viewModel.loadCharacters(visibleIDs: [4])

        #expect(try await viewModel.character(id: 8).id == 8)
        #expect(await repository.singleRequests.isEmpty)
        #expect(try await viewModel.character(id: 300).id == 300)
        #expect(try await viewModel.character(id: 300).id == 300)
        #expect(await repository.singleRequests == [300])
    }

    @Test("A fling skips intermediate rows and revisiting loaded rows makes no request", .timeLimit(.minutes(1)))
    func skipsIntermediateRows() async throws {
        let repository = CharacterBatchRecorder()
        let settling = Gate()
        let settled = Gate()
        let viewModel = makeViewModel(characterIDs: Array(1...1_000), repository: repository) { duration in
            if duration == .milliseconds(200) {
                await settling.open()
                await settled.wait()
            }
        }
        await viewModel.loadCharacters(visibleIDs: [1, 2])

        let passingRows = Task { await viewModel.loadCharacters(visibleIDs: [200, 201]) }
        await settling.wait()
        passingRows.cancel()
        await settled.open()
        await passingRows.value

        await viewModel.loadCharacters(visibleIDs: [599, 600])
        await viewModel.loadCharacters(visibleIDs: [1, 2])

        #expect(await repository.requests == [
            Array(1...40), Array(41...80), Array(561...600), Array(601...640),
        ])
        #expect(viewModel.characters.count == 160)
    }

    @Test("A new viewport waits for the active batch instead of requesting it again", .timeLimit(.minutes(1)))
    func reusesInFlightBatch() async throws {
        let gate = Gate()
        let repository = CharacterBatchRecorder(firstBatchGate: gate, unavailableID: 3)
        let viewModel = makeViewModel(characterIDs: Array(1...300), repository: repository)
        let first = Task { await viewModel.loadCharacters(visibleIDs: [1, 2]) }
        while await repository.requests.isEmpty { await Task.yield() }
        #expect(viewModel.unavailableIDs.isEmpty)

        first.cancel()
        let last = Task { await viewModel.loadCharacters(visibleIDs: [2, 3]) }
        await gate.open()
        await first.value
        await last.value

        #expect(await repository.requests == [Array(1...40), Array(41...80)])
        #expect(Set(viewModel.characters.keys) == Set(1...80).subtracting([3]))
        #expect(viewModel.unavailableIDs == [3])
    }

    @Test("A failed character is not requested again while scrolling")
    func scrollingDoesNotRetryFailures() async {
        let repository = CharacterBatchRecorder(unavailableID: 2)
        let viewModel = makeViewModel(characterIDs: [1, 2, 3], repository: repository)

        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])
        await viewModel.loadCharacters(visibleIDs: [1, 2])
        await viewModel.loadCharacters(visibleIDs: [2, 3])

        #expect(await repository.requests == [[1, 2, 3]])
        #expect(viewModel.hasFailedRows(among: [2, 3]))
        #expect(!viewModel.hasFailedRows(among: [1, 3]))
    }

    @Test("Retry requests only the characters that failed, and shows the bar again if they still fail")
    func retryRequestsFailedCharacters() async {
        let repository = CharacterBatchRecorder(unavailableID: 2)
        let viewModel = makeViewModel(characterIDs: [1, 2, 3], repository: repository)
        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])

        viewModel.clearFailures()
        #expect(!viewModel.hasFailedRows(among: [1, 2, 3]))
        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])
        #expect(viewModel.hasFailedRows(among: [1, 2, 3]))

        await repository.setUnavailableID(nil)
        viewModel.clearFailures()
        await viewModel.loadCharacters(visibleIDs: [1, 2, 3])

        #expect(await repository.requests == [[1, 2, 3], [2], [2]])
        #expect(viewModel.characters[2]?.name == "Character 2")
        #expect(!viewModel.hasFailedRows(among: [1, 2, 3]))
    }
}

@MainActor
private func makeViewModel(
    characterIDs: [Int] = [],
    repository: CharacterBatchRecorder,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }
) -> CharacterListViewModel {
    CharacterListViewModel(
        characterIDs: characterIDs,
        repository: repository,
        loadThumbnail: PortraitLoader(repository: repository).loadThumbnail,
        sleep: sleep
    )
}

private actor CharacterBatchRecorder: CharacterRepository, PortraitRepository {
    private(set) var requests: [[Int]] = []
    private(set) var portraitRequests: [URL] = []
    private(set) var singleRequests: [Int] = []
    let firstBatchGate: Gate?
    let secondBatchGate: Gate?
    private(set) var unavailableID: Int?
    let portraitURL: URL?
    let firstPortraitError: RepositoryError?

    init(
        firstBatchGate: Gate? = nil,
        secondBatchGate: Gate? = nil,
        unavailableID: Int? = nil,
        portraitURL: URL? = nil,
        firstPortraitError: RepositoryError? = nil
    ) {
        self.firstBatchGate = firstBatchGate
        self.secondBatchGate = secondBatchGate
        self.unavailableID = unavailableID
        self.portraitURL = portraitURL
        self.firstPortraitError = firstPortraitError
    }

    func setUnavailableID(_ id: Int?) {
        unavailableID = id
    }

    func characters(ids: [Int]) async -> [Int: CharacterDetails] {
        requests.append(ids)
        if requests.count == 1 {
            await firstBatchGate?.wait()
        } else if requests.count == 2 {
            await secondBatchGate?.wait()
        }
        return Dictionary(uniqueKeysWithValues: ids.filter { $0 != unavailableID }.map { ($0, makeCharacter($0)) })
    }

    func character(id: Int) async throws -> CharacterDetails {
        singleRequests.append(id)
        return makeCharacter(id)
    }
    func portrait(for character: CharacterDetails) async throws -> Data {
        guard let url = character.imageURL else { throw RepositoryError.notFound }
        portraitRequests.append(url)
        if portraitRequests.count == 1, let firstPortraitError { throw firstPortraitError }
        return RecordedResponses.portrait
    }

    private func makeCharacter(_ id: Int) -> CharacterDetails {
        CharacterDetails(
            id: id,
            name: "Character \(id)",
            status: .unknown,
            species: "",
            originName: "",
            episodeCount: 0,
            imageURL: portraitURL
        )
    }
}
