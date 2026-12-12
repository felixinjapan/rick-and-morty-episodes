#if DEBUG
import Foundation

extension AppDependencies {
    static func makePreviewRepositories(
        configuration: AppConfiguration,
        networkUnavailable: Bool = false
    ) -> Repositories {
        let api: any RickAndMortyAPI = networkUnavailable
            ? UnavailableRickAndMortyAPI()
            : LiveRickAndMortyAPI.recorded()
        return makeRepositories(
            api: api,
            cacheDirectory: .temporaryDirectory.appending(path: "Previews/\(UUID().uuidString)"),
            characterMaxAge: configuration.characterMaxAge
        )
    }

    @MainActor
    static func makePreviewScreens(networkUnavailable: Bool = false) -> CharacterScreens {
        let repositories = makePreviewRepositories(
            configuration: .production, networkUnavailable: networkUnavailable
        )
        return CharacterScreens(
            characters: repositories.characters,
            portraits: repositories.portraits,
            exporter: makePreviewExporter().export
        )
    }

    static func makePreviewPortraitLoader() -> LoadThumbnail {
        PortraitLoader(repository: makePreviewRepositories(configuration: .production).portraits).loadThumbnail
    }

    static func makePreviewExporter() -> CharacterExporter {
        CharacterExporter(directory: .temporaryDirectory.appending(path: "Previews/Exports"))
    }
}
#endif
