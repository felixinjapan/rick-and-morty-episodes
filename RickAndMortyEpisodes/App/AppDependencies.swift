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
        let source = makeDataSource(configuration: configuration, arguments: arguments)
        return makeRepositories(
            api: source.api,
            cacheDirectory: source.cacheDirectory,
            characterMaxAge: configuration.characterMaxAge
        )
    }

    static func makeRepositories(
        api: any RickAndMortyAPI,
        cacheDirectory: URL,
        characterMaxAge: TimeInterval
    ) -> Repositories {
        // Episodes and character details, in one database shared by both repositories.
        let dataStore = SwiftDataStore(
            directory: cacheDirectory.appending(path: "database", directoryHint: .isDirectory)
        )
        // Character portraits, saved as image files.
        let portraitStore = PortraitStore(
            directory: cacheDirectory.appending(path: "portraits", directoryHint: .isDirectory)
        )

        return Repositories(
            episodes: DefaultEpisodeRepository(api: api, store: dataStore),
            characters: DefaultCharacterRepository(
                api: api,
                store: dataStore,
                policy: CharacterCachePolicy(maxAge: characterMaxAge)
            ),
            portraits: DefaultPortraitRepository(api: api, store: portraitStore)
        )
    }

    /// The temporary folder is enough: the file only has to last until the share sheet has copied it.
    static func makeExporter() -> CharacterExporter {
        CharacterExporter(directory: .temporaryDirectory.appending(path: "Exports", directoryHint: .isDirectory))
    }
}

private extension AppDependencies {
    struct DataSource {
        let api: any RickAndMortyAPI
        let cacheDirectory: URL
    }

    /// The live API, unless a debug build asks for stub data with launch arguments or the
    /// `stubEdgeCases` default.
    static func makeDataSource(
        configuration: AppConfiguration,
        arguments: [String]
    ) -> DataSource {
        #if DEBUG
        if let uiTesting = UITestEnvironment(arguments: arguments) {
            DataSource(api: uiTesting.api, cacheDirectory: uiTesting.cacheDirectory)
        } else if QAEdgeCaseStubs.isEnabled(arguments) {
            DataSource(api: QAEdgeCaseStubs.makeAPI(), cacheDirectory: QAEdgeCaseStubs.cacheDirectory)
        } else {
            makeLiveDataSource(
                configuration: configuration,
                transport: .delayed(makeLiveTransport(configuration), by: QAEdgeCaseStubs.networkDelay())
            )
        }
        #else
        makeLiveDataSource(configuration: configuration, transport: makeLiveTransport(configuration))
        #endif
    }

    static func makeLiveDataSource(
        configuration: AppConfiguration,
        transport: HTTPTransport
    ) -> DataSource {
        DataSource(
            api: LiveRickAndMortyAPI(baseURL: configuration.apiBaseURL, transport: transport),
            cacheDirectory: .applicationSupportDirectory
        )
    }

    static func makeLiveTransport(_ configuration: AppConfiguration) -> HTTPTransport {
        .urlSession(.api(
            requestTimeout: configuration.requestTimeout,
            resourceTimeout: configuration.resourceTimeout
        ))
    }
}
