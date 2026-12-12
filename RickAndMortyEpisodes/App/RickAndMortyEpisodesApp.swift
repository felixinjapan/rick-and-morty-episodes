import SwiftUI

@main
struct RickAndMortyEpisodesApp: App {
    @Environment(\.scenePhase) private var appPhase
    private let root: AppRoot
    private let scheduleBackgroundRefresh: @Sendable () -> Void

    init() {
        let configuration = AppConfiguration.production
        let repositories = AppDependencies.makeRepositories(configuration: configuration)
        root = AppRoot(
            repositories: repositories,
            exporter: AppDependencies.makeExporter().export,
            freshnessInterval: configuration.freshnessInterval
        )
        scheduleBackgroundRefresh = {
            BackgroundRefresh.schedule(minimumInterval: configuration.freshnessInterval)
        }
    }

    var body: some Scene {
        WindowGroup {
            EpisodeListView(
                screens: root.characterScreens,
                makeViewModel: root.makeEpisodeListViewModel
            )
        }
        .onChange(of: appPhase) { _, newPhase in
            if newPhase == .background { scheduleBackgroundRefresh() }
        }
        .backgroundTask(
            .appRefresh(BackgroundRefresh.taskIdentifier)
        ) { [episodes = root.episodeRepository, scheduleNext = scheduleBackgroundRefresh] in
            await BackgroundRefresh.perform(using: episodes, scheduleNext: scheduleNext)
        }
    }
}
