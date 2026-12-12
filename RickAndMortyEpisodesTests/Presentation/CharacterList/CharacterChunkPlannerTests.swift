import Testing
@testable import RickAndMortyEpisodes

@Suite("Character chunk planner")
struct CharacterChunkPlannerTests {
    @Test("Every chunk holds 40 rows")
    func chunkBoundaries() {
        let planner = CharacterChunkPlanner(characterIDs: Array(1...300))

        #expect(planner.chunk(at: 0) == 0..<40)
        #expect(planner.chunk(at: 39) == 0..<40)
        #expect(planner.chunk(at: 40) == 40..<80)
        #expect(planner.chunk(at: 79) == 40..<80)
    }

    @Test("The last chunk stops at the end of the list")
    func lastChunkIsClipped() {
        let planner = CharacterChunkPlanner(characterIDs: Array(1...130))

        #expect(planner.chunk(at: 125) == 120..<130)
        #expect(CharacterChunkPlanner(characterIDs: Array(1...15)).chunk(at: 0) == 0..<15)
    }

    @Test("The chunk after the visible rows is prefetched")
    func prefetchesNextChunk() {
        let plan = CharacterChunkPlanner(characterIDs: Array(1...300)).chunks(for: [1, 2, 3])

        #expect(plan.visible == [0..<40])
        #expect(plan.prefetch == 40..<80)
    }

    @Test("A short list has nothing to prefetch")
    func shortList() {
        let plan = CharacterChunkPlanner(characterIDs: Array(1...15)).chunks(for: [14, 15])

        #expect(plan.visible == [0..<15])
        #expect(plan.prefetch == nil)
    }

    @Test("The last chunk has nothing to prefetch")
    func lastChunk() {
        let plan = CharacterChunkPlanner(characterIDs: Array(1...60)).chunks(for: [41, 42])

        #expect(plan.visible == [40..<60])
        #expect(plan.prefetch == nil)
    }

    @Test("A far jump skips the chunks in between")
    func farJump() {
        let plan = CharacterChunkPlanner(characterIDs: Array(1...10_000)).chunks(for: [5_001, 5_002])

        #expect(plan.visible == [5_000..<5_040])
        #expect(plan.prefetch == 5_040..<5_080)
    }

    @Test("Rows in two chunks plan both, and prefetch the one after the last")
    func rowsInTwoChunks() {
        let plan = CharacterChunkPlanner(characterIDs: Array(1...400)).chunks(for: [39, 40, 41])

        #expect(plan.visible == [0..<40, 40..<80])
        #expect(plan.prefetch == 80..<120)
    }

    @Test("IDs that are not in the list, or no visible rows, plan nothing")
    func nothingToPlan() {
        let planner = CharacterChunkPlanner(characterIDs: Array(1...50))

        #expect(planner.chunks(for: []).visible.isEmpty)
        #expect(planner.chunks(for: [999]).visible.isEmpty)
        #expect(planner.chunks(for: [999]).prefetch == nil)
    }

    @Test("Nearby IDs reach two rows past the visible ones, within the list")
    func nearbyIDs() {
        let planner = CharacterChunkPlanner(characterIDs: Array(1...10))

        #expect(planner.nearbyIDs(for: [5], padding: 2) == [3, 4, 5, 6, 7])
        #expect(planner.nearbyIDs(for: [1], padding: 2) == [1, 2, 3])
        #expect(planner.nearbyIDs(for: [10], padding: 2) == [8, 9, 10])
        #expect(planner.nearbyIDs(for: [999], padding: 2) == [999])
    }

    @Test("A chunk's IDs follow the list's order")
    func idsInChunk() {
        let planner = CharacterChunkPlanner(characterIDs: [7, 3, 9, 1])

        #expect(Array(planner.ids(in: 1..<3)) == [3, 9])
    }
}
