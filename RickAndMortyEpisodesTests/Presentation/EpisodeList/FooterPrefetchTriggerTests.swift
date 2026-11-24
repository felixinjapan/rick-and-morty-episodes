import CoreGraphics
import Testing
@testable import RickAndMortyEpisodes

@Suite("Footer prefetch trigger")
struct FooterPrefetchTriggerTests {
    /// A phone-sized screen from y = 0 to y = 800. With the default 120 point lead, the footer is
    /// near until its top reaches y = 920.
    private let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)

    @Test("The footer is near from the top of the screen to 120 points below it", arguments: [
        (minY: 700, isNear: true),    // on screen
        (minY: 919, isNear: true),    // just inside the lead
        (minY: 920, isNear: false),   // at the lead
        (minY: -49, isNear: true),    // bottom edge just below the top of the screen
        (minY: -50, isNear: false),   // scrolled off the top
    ] as [(minY: CGFloat, isNear: Bool)])
    func boundaries(minY: CGFloat, isNear: Bool) {
        let footer = CGRect(x: 0, y: minY, width: 400, height: 50)
        #expect(FooterPrefetchTrigger().isNear(footer, viewport: viewport) == isNear)
    }

    @Test("A rectangle that is not laid out yet is never near")
    func emptyRectangles() {
        let trigger = FooterPrefetchTrigger()
        #expect(!trigger.isNear(.zero, viewport: viewport))
        #expect(!trigger.isNear(CGRect(x: 0, y: 700, width: 400, height: 50), viewport: .zero))
    }
}
