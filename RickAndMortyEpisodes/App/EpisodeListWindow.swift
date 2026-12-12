import SwiftUI

struct EpisodeListWindow: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var lazyViewModel: LazyValue<EpisodeListViewModel>
    private let screens: CharacterScreens

    init(
        screens: CharacterScreens,
        makeViewModel: @escaping @MainActor () -> EpisodeListViewModel
    ) {
        self.screens = screens
        _lazyViewModel = State(initialValue: LazyValue(makeViewModel))
    }

    var body: some View {
        let viewModel = lazyViewModel.value
        EpisodeListView(viewModel: viewModel, screens: screens)
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active { Task { await viewModel.refreshIfNeeded() } }
            }
    }
}
