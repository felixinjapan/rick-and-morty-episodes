@MainActor
struct CharacterScreens {
    let makeCharacterList: (Episode) -> CharacterListViewModel
    /// `resolveCharacter` loads the character's current details; the route may carry saved ones.
    let makeCharacterDetail: (CharacterRoute, _ resolveCharacter: @escaping () async throws -> CharacterDetails)
        -> CharacterDetailViewModel
}

extension CharacterScreens {
    init(
        characters: any CharacterRepository,
        portraits: any PortraitRepository,
        exporter: @escaping ExportCharacter
    ) {
        let thumbnails = PortraitLoader(repository: portraits).loadThumbnail
        // The detail portrait is 200 points, or 600 pixels on a 3x display.
        let detailPortraits = PortraitLoader(repository: portraits, maxPixelSize: 600).loadThumbnail
        self.init(
            makeCharacterList: { episode in
                CharacterListViewModel(
                    characterIDs: episode.characterIDs, repository: characters, loadThumbnail: thumbnails
                )
            },
            makeCharacterDetail: { route, resolveCharacter in
                CharacterDetailViewModel(
                    characterID: route.id,
                    character: route.character,
                    loadThumbnail: detailPortraits,
                    exporter: exporter,
                    resolveCharacter: resolveCharacter
                )
            }
        )
    }
}
