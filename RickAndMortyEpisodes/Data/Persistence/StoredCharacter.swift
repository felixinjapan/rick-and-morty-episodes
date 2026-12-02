import Foundation

struct StoredCharacter: Sendable, Equatable {
    let details: CharacterDetails
    let savedAt: Date
}
