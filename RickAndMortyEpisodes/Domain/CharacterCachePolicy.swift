import Foundation

/// Details expire so that a character's episode count catches up with new episodes.
struct CharacterCachePolicy: Sendable {
    let maxAge: TimeInterval

    func isFresh(
        savedAt: Date,
        now: Date
    ) -> Bool {
        now.timeIntervalSince(savedAt) < maxAge
    }
}
