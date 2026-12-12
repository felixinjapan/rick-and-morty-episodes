import Foundation

/// For the character list, which shows only names and portraits.
/// Status and episode count change with new episodes, so the detail screen asks the server instead.
struct CharacterCachePolicy: Sendable {
    let maxAge: TimeInterval

    func isFresh(
        savedAt: Date,
        now: Date
    ) -> Bool {
        now.timeIntervalSince(savedAt) < maxAge
    }
}
