import CoreGraphics
import Testing
@testable import RickAndMortyEpisodes

@Suite("Cast row visibility")
struct CastRowVisibilityTests {
    /// A phone-sized screen from y = 0 to y = 800. Rows are 60 points tall, so half is 30.
    private let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)

    @Test("A row is visible when at least half of it is on screen", arguments: [
        (minY: 100, isVisible: true),    // fully on screen
        (minY: 770, isVisible: true),    // exactly half at the bottom
        (minY: 771, isVisible: false),   // just under half at the bottom
        (minY: -30, isVisible: true),    // exactly half at the top
        (minY: -31, isVisible: false),   // just under half at the top
        (minY: 900, isVisible: false),   // off screen
    ] as [(minY: CGFloat, isVisible: Bool)])
    func boundaries(
        minY: CGFloat,
        isVisible: Bool
    ) {
        let row = CGRect(x: 0, y: minY, width: 400, height: 60)
        #expect(CastRowVisibility().isVisible(row, viewport: viewport) == isVisible)
    }

    @Test("A rectangle that is not laid out yet is never visible")
    func notLaidOut() {
        let visibility = CastRowVisibility()
        #expect(!visibility.isVisible(CGRect(x: 0, y: 100, width: 400, height: 0), viewport: viewport))
        #expect(!visibility.isVisible(CGRect(x: 0, y: 100, width: 400, height: 60), viewport: .zero))
    }
}
