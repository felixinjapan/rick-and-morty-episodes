import Foundation

/// Decides which portraits to load, and which to drop when there are too many.
/// It only keeps track; `CharacterListPortraits` holds the images.
struct PortraitLoadPolicy {
    static let capacity = 128
    static let concurrentLoads = 3
    static let retryDelay: Duration = .seconds(30)

    private struct Entry {
        /// When a failed portrait may be tried again, or `nil` if it loaded.
        let retryAfter: ContinuousClock.Instant?
        /// When it was last asked for, as a running number; the lowest is dropped first.
        var request: Int
    }

    private var remembered: [URL: Entry] = [:]
    private var requestCount = 0

    func needsLoad(
        _ url: URL,
        at now: ContinuousClock.Instant
    ) -> Bool {
        guard let entry = remembered[url] else { return true }
        return entry.retryAfter.map { $0 <= now } ?? false
    }

    @discardableResult
    mutating func request(_ url: URL) -> Int {
        requestCount += 1
        remembered[url]?.request = requestCount
        return requestCount
    }

    /// Returns the URL to evict if the cache is full: the least recently requested, off screen first.
    @discardableResult
    mutating func remember(
        _ outcome: PortraitResult,
        for url: URL,
        at now: ContinuousClock.Instant,
        requestedAt: Int? = nil,
        protecting visibleURLs: Set<URL> = []
    ) -> URL? {
        let request = requestedAt ?? self.request(url)
        let retryAfter: ContinuousClock.Instant? = if case .unavailable = outcome {
            now.advanced(by: Self.retryDelay)
        } else {
            nil
        }
        remembered[url] = Entry(retryAfter: retryAfter, request: request)

        guard remembered.count > Self.capacity else { return nil }
        let evicted = remembered.min { left, right in
            let leftVisible = visibleURLs.contains(left.key)
            let rightVisible = visibleURLs.contains(right.key)
            if leftVisible != rightVisible { return !leftVisible }
            return left.value.request < right.value.request
        }?.key
        if let evicted { remembered[evicted] = nil }
        return evicted
    }
}
