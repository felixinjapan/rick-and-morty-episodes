import Foundation

/// Splits the characters into chunks, so the first screen fills quickly and each request stays small.
/// The app loads one chunk ahead; no episode so far needs more than two.
struct CharacterChunkPlanner {
    private let chunkSize = 40

    private let characterIDs: [Int]
    private let rowByID: [Int: Int]

    init(characterIDs: [Int]) {
        self.characterIDs = characterIDs
        rowByID = Dictionary(uniqueKeysWithValues: characterIDs.enumerated().map { ($0.element, $0.offset) })
    }

    func ids(in chunk: Range<Int>) -> ArraySlice<Int> {
        characterIDs[chunk]
    }

    /// The visible IDs plus `padding` rows above and below, to load portraits just before they appear.
    func nearbyIDs(
        for visibleIDs: Set<Int>,
        padding: Int
    ) -> Set<Int> {
        var nearby = visibleIDs
        for id in visibleIDs {
            guard let index = rowByID[id] else { continue }
            let start = max(0, index - padding)
            let end = min(characterIDs.count, index + padding + 1)
            nearby.formUnion(characterIDs[start..<end])
        }
        return nearby
    }

    /// The chunk holding a row: rows 0–39, then 40–79 and so on.
    func chunk(at row: Int) -> Range<Int> {
        let chunkNumber = row / chunkSize
        let start = chunkNumber * chunkSize
        let end = min(start + chunkSize, characterIDs.count)
        return start..<end
    }

    /// Decides which chunks to load for the rows on screen.
    /// `visible` has every chunk with a row on screen.
    /// `prefetch` is the next chunk, or `nil` at the end of the list.
    func chunks(for visibleIDs: Set<Int>) -> (visible: [Range<Int>], prefetch: Range<Int>?) {
        let rows = visibleIDs.compactMap { rowByID[$0] }
        guard let lastRow = rows.max() else { return ([], nil) }

        let visible = Set(rows.map(chunk(at:))).sorted { $0.lowerBound < $1.lowerBound }
        let nextRow = chunk(at: lastRow).upperBound
        return (visible, nextRow < characterIDs.count ? chunk(at: nextRow) : nil)
    }
}
