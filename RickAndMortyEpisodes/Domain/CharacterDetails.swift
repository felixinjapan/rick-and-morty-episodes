import Foundation

struct CharacterDetails: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let status: CharacterStatus
    let species: String
    let originName: String
    let episodeCount: Int
    let imageURL: URL?
}

#if DEBUG
extension CharacterDetails {
    /// Sample data for SwiftUI previews.
    static let preview = CharacterDetails(
        id: 1,
        name: "Rick Sanchez",
        status: .alive,
        species: "Human",
        originName: "Earth (C-137)",
        episodeCount: 51,
        imageURL: URL(string: "https://rickandmortyapi.com/api/character/avatar/1.jpeg")
    )
}
#endif
