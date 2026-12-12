#if DEBUG
import Foundation

struct UITestEnvironment {
    let api: any RickAndMortyAPI
    let cacheDirectory: URL

    // One flat list of launch flags is easier to follow than splitting it up.
    // swiftlint:disable:next cyclomatic_complexity
    init?(arguments: [String]) {
        if arguments.contains("-paginationDemo") {
            cacheDirectory = URL.temporaryDirectory.appending(path: "Pagination Demo", directoryHint: .isDirectory)
            if arguments.contains("-resetCache") {
                try? FileManager.default.removeItem(at: cacheDirectory)
            }
            let delay = QAEdgeCaseStubs.networkDelay()
            api = DelayedEpisodeFeed(characterData: .endless, characterDelay: delay > 0 ? .seconds(delay) : nil)
            return
        }

        guard arguments.contains("-uiTesting") else { return nil }
        let delayedFeed = arguments.contains("-delayedEpisodeFeed")
        let emptyCatalogue = arguments.contains("-emptyCatalogue")
        let characterData: DelayedEpisodeFeed.CharacterData = if arguments.contains("-characterEdgeCases") {
            .edgeCases
        } else if arguments.contains("-endlessCharacters") {
            .endless
        } else {
            .recorded
        }
        let cacheName = if delayedFeed {
            characterData.rawValue
        } else if emptyCatalogue {
            "Empty Catalogue"
        } else {
            "UI Testing"
        }
        cacheDirectory = URL.temporaryDirectory.appending(path: cacheName)
        if arguments.contains("-resetCache") {
            try? FileManager.default.removeItem(at: cacheDirectory)
        }
        api = if arguments.contains("-networkUnavailable") {
            UnavailableRickAndMortyAPI()
        } else if emptyCatalogue {
            EmptyRickAndMortyAPI()
        } else if delayedFeed {
            DelayedEpisodeFeed(characterData: characterData)
        } else {
            LiveRickAndMortyAPI.recorded()
        }
    }
}
#endif
