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
                api: uiTesting.api,
                cacheDirectory: uiTesting.cacheDirectory,
                characterMaxAge: configuration.characterMaxAge
            )
        }
        if QAEdgeCaseStubs.isEnabled(arguments) {
            return makeRepositories(
                api: QAEdgeCaseStubs.makeAPI(),
                cacheDirectory: QAEdgeCaseStubs.cacheDirectory,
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
        let databaseDirectory = cacheDirectory.appending(
            path: "database",
            directoryHint: .isDirectory
        )
        let portraitsDirectory = cacheDirectory.appending(
            path: "portraits",
            directoryHint: .isDirectory
        )

        // Shared, so both repositories use one database container.
        let store = SwiftDataStore(directory: databaseDirectory)

        let episodes = DefaultEpisodeRepository(
            api: api,
            store: store
        )
        return Repositories(
            episodes: episodes,
            characters: DefaultCharacterRepository(
                api: api,
                store: store,
                policy: CharacterCachePolicy(maxAge: characterMaxAge)
            ),
            portraits: DefaultPortraitRepository(
                api: api,
                store: PortraitStore(directory: portraitsDirectory)
            )
        )
    }

    /// The temporary folder is enough: the file only has to last until the share sheet has copied it.
    static func makeExporter() -> CharacterExporter {
        CharacterExporter(directory: URL.temporaryDirectory.appending(path: "Exports", directoryHint: .isDirectory))
    }
}
