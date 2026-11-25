import Foundation

/// Owns the shared dependencies and creates a fresh episode list view model for each window.
@MainActor
final class AppRoot {
    let episodeRepository: any EpisodeRepository
    let characterScreens: CharacterScreens
    private let refreshPolicy: EpisodeRefreshPolicy

    init(
        repositories: AppDependencies.Repositories,
        exporter: @escaping ExportCharacter,
        freshnessInterval: TimeInterval
    ) {
        episodeRepository = repositories.episodes
        refreshPolicy = EpisodeRefreshPolicy(staleInterval: freshnessInterval)
        characterScreens = CharacterScreens(
            characters: repositories.characters, portraits: repositories.portraits, exporter: exporter
        )
    }

    func makeEpisodeListViewModel() -> EpisodeListViewModel {
        EpisodeListViewModel(repository: episodeRepository, refreshPolicy: refreshPolicy)
    }
}
