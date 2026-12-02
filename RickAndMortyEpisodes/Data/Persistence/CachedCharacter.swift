import Foundation

/// A file that doesn't decode, such as one with an older layout, is treated as not saved.
struct CachedCharacter: Codable {
    let id: Int
    let name: String
    let status: String
    let species: String
    let originName: String
    let episodeCount: Int
    let imageURL: URL?
    let savedAt: Date
}

extension CachedCharacter {
    init(_ stored: StoredCharacter) {
        let details = stored.details
        id = details.id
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
                id: id,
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
