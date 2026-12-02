import Foundation

enum AppDependencies {
    struct Repositories {
        let episodes: any EpisodeRepository
        let characters: any CharacterRepository
        let portraits: any PortraitRepository
    }

    static func makeRepositories(
        configuration: AppConfiguration,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Repositories {
        #if DEBUG
        if let uiTesting = UITestEnvironment(arguments: arguments) {
            return makeRepositories(
                api: uiTesting.api, cacheDirectory: uiTesting.cacheDirectory,
                characterMaxAge: configuration.characterMaxAge
            )
        }
        // DEBUG-only QA hook: edge-case stubs and a network delay for manual testing.
        if QAEdgeCaseStubs.isEnabled(arguments) {
            return makeRepositories(
                api: QAEdgeCaseStubs.makeAPI(), cacheDirectory: QAEdgeCaseStubs.cacheDirectory,
                characterMaxAge: configuration.characterMaxAge
            )
        }
        #endif

        let session = URLSession.api(
            requestTimeout: configuration.requestTimeout,
            resourceTimeout: configuration.resourceTimeout
        )
        var transport = HTTPTransport.urlSession(session)
        #if DEBUG
        transport = .delayed(transport, by: QAEdgeCaseStubs.networkDelay())
        #endif
        let api = LiveRickAndMortyAPI(
            baseURL: configuration.apiBaseURL,
            transport: transport
        )

        return makeRepositories(
            api: api,
            cacheDirectory: .applicationSupportDirectory,
            characterMaxAge: configuration.characterMaxAge
        )
    }

    static func makeRepositories(
        api: any RickAndMortyAPI,
        cacheDirectory: URL,
        characterMaxAge: TimeInterval
    ) -> Repositories {
        let episodesFile = cacheDirectory.appending(
            path: FileEpisodeStore.defaultFileName
        )
        let charactersDirectory = cacheDirectory.appending(
            path: "characters",
            directoryHint: .isDirectory
        )
        let portraitsDirectory = cacheDirectory.appending(
            path: "portraits",
            directoryHint: .isDirectory
        )

        let episodes = DefaultEpisodeRepository(
            api: api,
            store: FileEpisodeStore(fileURL: episodesFile)
        )
        return Repositories(
            episodes: episodes,
            characters: DefaultCharacterRepository(
                api: api,
                store: FileCharacterStore(directory: charactersDirectory),
                policy: CharacterCachePolicy(maxAge: characterMaxAge)
            ),
            portraits: DefaultPortraitRepository(
                api: api,
                store: PortraitStore(directory: portraitsDirectory)
            )
        )
    }

    /// The share sheet asks for the file when the user picks a destination (Save to Files, AirDrop,
    /// another app), so it only has to exist briefly; the temporary folder is cleared by the system.
    static func makeExporter() -> CharacterExporter {
        CharacterExporter(directory: URL.temporaryDirectory.appending(path: "Exports", directoryHint: .isDirectory))
    }
}
