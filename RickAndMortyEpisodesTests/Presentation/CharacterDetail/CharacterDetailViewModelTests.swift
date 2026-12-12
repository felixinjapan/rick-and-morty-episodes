import Foundation
import Testing
@testable import RickAndMortyEpisodes

@MainActor
@Suite("Character detail view model", TemporaryTestDirectory())
struct CharacterDetailViewModelTests {
    @Test("Loads the character, then offers an export file that is written only when asked for")
    func loadAndExport() async throws {
        let directory = TemporaryTestDirectory.current.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let api = StubAPI(characters: [1: .success(.rick)])
        let repository = DefaultCharacterRepository.makeTemporary(api: api)
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            loadThumbnail: PortraitLoader(repository: DefaultPortraitRepository.makeTemporary(api: api)).loadThumbnail,
            exporter: CharacterExporter(directory: directory).export
        ) {
            try await repository.character(id: 1)
        }

        await viewModel.load()
        #expect(viewModel.state == .loaded(.rick))

        let file = try #require(viewModel.exportFile)
        #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))

        let url = try file.write()
        #expect(url.lastPathComponent == "Character-1-Rick-Sanchez.txt")
        #expect(try String(contentsOf: url, encoding: .utf8) == CharacterExporter.text(for: .rick))
    }

    @Test("Passed details show at once, then update from the server", .timeLimit(.minutes(1)))
    func passedDetailsAreUpdated() async {
        let gate = Gate()
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            character: .rick,
            loadThumbnail: PortraitLoader(
                repository: DefaultPortraitRepository.makeTemporary(api: StubAPI())
            ).loadThumbnail,
            exporter: CharacterExporter(directory: TemporaryTestDirectory.current).export
        ) {
            await gate.wait()
            return .deadRick
        }

        let load = Task { await viewModel.load() }
        await Task.yield()
        #expect(viewModel.state == .loaded(.rick))

        await gate.open()
        await load.value
        #expect(viewModel.state == .loaded(.deadRick))
    }

    @Test("An invalid portrait shows a fallback while keeping the character details")
    func invalidPortrait() async throws {
        let url = try #require(CharacterDetails.rick.imageURL)
        let repository = DefaultPortraitRepository.makeTemporary(api: StubAPI(portraits: [url: .success(Data([0]))]))
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            character: .rick,
            loadThumbnail: PortraitLoader(repository: repository).loadThumbnail,
            exporter: CharacterExporter(
                directory: TemporaryTestDirectory.current.appending(path: UUID().uuidString)
            ).export
        ) {
            throw RepositoryError.notFound
        }

        guard case .loading = viewModel.portraitPhase else {
            Issue.record("Expected the portrait to start in the loading state")
            return
        }
        await viewModel.loadPortrait()

        #expect(viewModel.state == .loaded(.rick))
        guard case .failed = viewModel.portraitPhase else {
            Issue.record("Expected the portrait to fall back after invalid image data")
            return
        }
    }

    @Test("A failed load shows an error with no export, and can be retried")
    func retryAfterFailure() async {
        let api = StubAPI()
        let repository = DefaultCharacterRepository.makeTemporary(api: api)
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            loadThumbnail: PortraitLoader(repository: DefaultPortraitRepository.makeTemporary(api: api)).loadThumbnail,
            exporter: CharacterExporter(
                directory: TemporaryTestDirectory.current.appending(path: UUID().uuidString)
            ).export
        ) {
            try await repository.character(id: 1)
        }

        await viewModel.load()
        #expect(viewModel.state == .failed(message: RepositoryError.notFound.userMessage))
        #expect(viewModel.exportFile == nil)

        await api.setCharacter(1, .success(.rick))
        await viewModel.load()
        #expect(viewModel.state == .loaded(.rick))
    }

    @Test("A downloaded portrait is shown at the detail size")
    func portraitLoads() async throws {
        let url = try #require(CharacterDetails.rick.imageURL)
        let repository = DefaultPortraitRepository.makeTemporary(
            api: StubAPI(portraits: [url: .success(RecordedResponses.portrait)])
        )
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            character: .rick,
            loadThumbnail: PortraitLoader(repository: repository).loadThumbnail,
            exporter: CharacterExporter(
                directory: TemporaryTestDirectory.current.appending(path: UUID().uuidString)
            ).export
        ) {
            throw RepositoryError.notFound
        }

        await viewModel.loadPortrait()

        guard case .loaded = viewModel.portraitPhase else {
            Issue.record("Expected the downloaded portrait to be shown")
            return
        }
    }

    @Test("Passed details stay ready to export when updating them fails, and a failed write throws")
    func exportFailure() async throws {
        let blocker = try makeTemporaryBlockingFile()
        defer { try? FileManager.default.removeItem(at: blocker) }
        let viewModel = CharacterDetailViewModel(
            characterID: 1,
            character: .rick,
            loadThumbnail: PortraitLoader(
                repository: DefaultPortraitRepository.makeTemporary(api: StubAPI())
            ).loadThumbnail,
            exporter: CharacterExporter(directory: blocker.appending(path: "Exports")).export
        ) {
            throw RepositoryError.notFound
        }

        await viewModel.load()
        #expect(viewModel.state == .loaded(.rick))

        let file = try #require(viewModel.exportFile)
        #expect(throws: (any Error).self) { try file.write() }
    }
}
