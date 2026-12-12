import Foundation

@MainActor
final class EpisodeCharacterPortraits {
    private var slots: [URL: PortraitSlot] = [:]
    private var policy = PortraitLoadPolicy()

    func phase(for url: URL?) -> CharacterPortraitPhase {
        guard let url else { return .failed }
        return slot(for: url).phase
    }

    func load(
        for characters: [CharacterDetails],
        protecting visible: Set<URL> = [],
        using loadThumbnail: @escaping LoadThumbnail
    ) async {
        guard !Task.isCancelled else { return }
        var seen: Set<URL> = []
        let now = ContinuousClock.now
        var pending = characters.compactMap { character -> (URL, CharacterDetails, Int)? in
            guard let url = character.imageURL, seen.insert(url).inserted else { return nil }
            let request = policy.request(url)
            return policy.needsLoad(url, at: now) ? (url, character, request) : nil
        }.makeIterator()

        await withTaskGroup(of: (URL, PortraitResult, Int)?.self) { group in
            func addNext() {
                guard let (url, character, request) = pending.next() else { return }
                group.addTask { await loadThumbnail(character).map { (url, $0, request) } }
            }
            for _ in 0..<PortraitLoadPolicy.concurrentLoads { addNext() }
            for await result in group {
                guard !Task.isCancelled else { return }
                addNext()
                if let (url, outcome, request) = result {
                    store(outcome, for: url, requestedAt: request, protecting: visible)
                }
            }
        }
    }

    private func slot(for url: URL) -> PortraitSlot {
        if let slot = slots[url] { return slot }
        let slot = PortraitSlot()
        slots[url] = slot
        return slot
    }

    private func store(
        _ outcome: PortraitResult,
        for url: URL,
        requestedAt request: Int,
        protecting visible: Set<URL>
    ) {
        if let evicted = policy.remember(outcome, for: url, at: .now, requestedAt: request, protecting: visible) {
            slots.removeValue(forKey: evicted)?.phase = .loading
            guard evicted != url else { return }
        }
        let slot = slot(for: url)
        switch outcome {
        case .image(let image): slot.phase = .loaded(image)
        case .unavailable: slot.phase = .failed
        }
    }
}
