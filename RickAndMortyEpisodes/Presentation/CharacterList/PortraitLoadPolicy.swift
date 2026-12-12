import Foundation

/// Decides which portraits to load, and which to drop when there are too many.
/// It only keeps track; `CharacterListPortraits` holds the images.
struct PortraitLoadPolicy {
    static let capacity = 128
    static let concurrentLoads = 6
    private let retryDelay: Duration = .seconds(30)

    private struct Entry {
        /// When a failed portrait may be tried again, or `nil` if it loaded.
        let retryAfter: ContinuousClock.Instant?
        /// When it was last asked for, as a running number; the lowest is dropped first.
        var requestOrder: Int
    }

    private var entries: [URL: Entry] = [:]
    private var requestCount = 0

    /// Whether a portrait is new, or failed long enough ago to try again.
    func needsLoad(
        _ url: URL,
        at now: ContinuousClock.Instant
    ) -> Bool {
        guard let entry = entries[url] else { return true }
        return entry.retryAfter.map { $0 <= now } ?? false
    }

    /// Notes that a portrait was just asked for, so it counts as recently used, and returns its order.
    @discardableResult
    mutating func request(_ url: URL) -> Int {
        requestCount += 1
        entries[url]?.requestOrder = requestCount
        return requestCount
    }

    /// Returns the URL to evict if the cache is full: the least recently requested, off screen first.
    @discardableResult
    mutating func remember(
        _ outcome: PortraitResult,
        for url: URL,
        at now: ContinuousClock.Instant,
        requestOrder: Int? = nil,
        protecting visibleURLs: Set<URL> = []
    ) -> URL? {
        let requestOrder = requestOrder ?? request(url)
        let retryAfter: ContinuousClock.Instant? = if case .unavailable = outcome {
            now.advanced(by: retryDelay)
        } else {
            nil
        }
        entries[url] = Entry(retryAfter: retryAfter, requestOrder: requestOrder)

        guard entries.count > Self.capacity else { return nil }
        let evicted = entries.min { left, right in
            let leftVisible = visibleURLs.contains(left.key)
            let rightVisible = visibleURLs.contains(right.key)
            if leftVisible != rightVisible { return !leftVisible }
            return left.value.requestOrder < right.value.requestOrder
        }?.key
        if let evicted { entries[evicted] = nil }
        return evicted
    }
}
