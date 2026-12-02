import Foundation

/// Tracks which portraits need loading and which outcomes the view layer should evict.
struct PortraitLoadPolicy {
    static let capacity = 128
    static let concurrentLoads = 3
    static let retryDelay: Duration = .seconds(30)

    private struct Entry {
        let retryAfter: ContinuousClock.Instant?
        var request: Int
    }

    private var remembered: [URL: Entry] = [:]
    private var requestCount = 0

    func needsLoad(_ url: URL, at now: ContinuousClock.Instant) -> Bool {
        guard let entry = remembered[url] else { return true }
        return entry.retryAfter.map { $0 <= now } ?? false
    }

    @discardableResult
    mutating func request(_ url: URL) -> Int {
        requestCount += 1
        remembered[url]?.request = requestCount
        return requestCount
    }

    /// Returns the least recently requested URL outside the viewport when the cache fills.
    @discardableResult
    mutating func remember(
        _ outcome: PortraitResult, for url: URL, at now: ContinuousClock.Instant,
        requestedAt: Int? = nil, protecting visible: Set<URL> = []
    ) -> URL? {
        let request = requestedAt ?? self.request(url)
        // A failed portrait is asked for again on a later cast load once the delay has passed.
        let retryAfter: ContinuousClock.Instant? = if case .unavailable = outcome {
            now.advanced(by: Self.retryDelay)
        } else {
            nil
        }
        remembered[url] = Entry(retryAfter: retryAfter, request: request)

        guard remembered.count > Self.capacity else { return nil }
        let evicted = remembered.min { left, right in
            let leftVisible = visible.contains(left.key)
            let rightVisible = visible.contains(right.key)
            if leftVisible != rightVisible { return !leftVisible }
            return left.value.request < right.value.request
        }?.key
        if let evicted { remembered[evicted] = nil }
        return evicted
    }
}
