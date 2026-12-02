import Foundation

/// When saved character details can be shown without asking the API again: until they reach
/// `maxAge`, so a character's episode count catches up with new episodes.
struct CharacterCachePolicy: Sendable {
    let maxAge: TimeInterval

    func isFresh(savedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(savedAt) < maxAge
    }
}
