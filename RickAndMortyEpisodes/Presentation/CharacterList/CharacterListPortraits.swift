import Foundation

@MainActor
final class CharacterListPortraits {
    private var slots: [URL: PortraitSlot] = [:]
    private var policy = PortraitLoadPolicy()

    func phase(for url: URL?) -> CharacterPortraitPhase {
        guard let url else { return .failed }
        return slot(for: url).phase
    }

    /// Loads the portraits that are not ready yet, in the order given.
    func load(
        for characters: [CharacterDetails],
        protecting visibleURLs: Set<URL> = [],
        using loadThumbnail: @escaping LoadThumbnail
    ) async {
        guard !Task.isCancelled else { return }
        var seen: Set<URL> = []
        let now = ContinuousClock.now
        var pending = characters.compactMap { character -> (url: URL, details: CharacterDetails, requestOrder: Int)? in
            guard let url = character.imageURL, seen.insert(url).inserted else { return nil }
            let requestOrder = policy.request(url)
            return policy.needsLoad(url, at: now) ? (url, character, requestOrder) : nil
        }.makeIterator()

        // Keeps a few downloads running: each one that finishes starts the next.
        await withTaskGroup(of: (url: URL, outcome: PortraitResult, requestOrder: Int)?.self) { group in
            func addNext() {
                guard let next = pending.next() else { return }
                group.addTask {
                    await loadThumbnail(next.details).map { (next.url, $0, next.requestOrder) }
                }
            }
            for _ in 0..<PortraitLoadPolicy.concurrentLoads { addNext() }
            for await result in group {
                guard !Task.isCancelled else { return }
                addNext()
                if let result {
                    store(result.outcome, for: result.url, requestOrder: result.requestOrder, protecting: visibleURLs)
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

    /// Shows a finished portrait, and drops an old one when there are too many.
    private func store(
        _ outcome: PortraitResult,
        for url: URL,
        requestOrder: Int,
        protecting visibleURLs: Set<URL>
    ) {
        if let evicted = policy.remember(
            outcome, for: url, at: .now, requestOrder: requestOrder, protecting: visibleURLs
        ) {
            slots.removeValue(forKey: evicted)?.phase = .loading
            // The new portrait can be the one dropped, if it has already scrolled off screen.
            guard evicted != url else { return }
        }
        let slot = slot(for: url)
        switch outcome {
        case .image(let image): slot.phase = .loaded(image)
        case .unavailable: slot.phase = .failed
        }
    }
}
