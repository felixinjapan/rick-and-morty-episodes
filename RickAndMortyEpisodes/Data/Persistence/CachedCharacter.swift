import Foundation
import SwiftData

@Model
final class CachedCharacter {
    @Attribute(.unique) var characterID: Int
    var name: String
    var status: String
    var species: String
    var originName: String
    var episodeCount: Int
    var imageURL: URL?
    var savedAt: Date

    init(_ stored: StoredCharacter) {
        let details = stored.details
        characterID = details.id
        name = details.name
        status = details.status.rawValue
        species = details.species
        originName = details.originName
        episodeCount = details.episodeCount
        imageURL = details.imageURL
        savedAt = stored.savedAt
    }

    func update(_ stored: StoredCharacter) {
        let details = stored.details
        name = details.name
        status = details.status.rawValue
        species = details.species
        originName = details.originName
        episodeCount = details.episodeCount
        imageURL = details.imageURL
        savedAt = stored.savedAt
    }

    func toDomain() -> StoredCharacter {
        StoredCharacter(
            details: CharacterDetails(
                id: characterID,
                name: name,
                status: CharacterStatus(apiValue: status),
                species: species,
                originName: originName,
                episodeCount: episodeCount,
                imageURL: imageURL
            ),
            savedAt: savedAt
        )
    }
}
