import CoreGraphics

/// Decides when the episode list's footer is close enough to the screen for the next page to start
/// loading. It only compares two rectangles, so it has no state and is easy to test on its own.
struct FooterPrefetchTrigger: Sendable {
    /// How far below the visible area the footer still counts as near. About two rows of lead time,
    /// independent of List's offscreen cell preparation, so the next page starts before the user
    /// reaches the bottom.
    let leadDistance: CGFloat

    init(leadDistance: CGFloat = 120) {
        self.leadDistance = leadDistance
    }

    /// Whether the footer is on screen or within `leadDistance` below it. Both rectangles are in
    /// global coordinates. An empty one means "not laid out yet", which is never near.
    func isNear(_ footerFrame: CGRect, viewport: CGRect) -> Bool {
        guard !footerFrame.isEmpty, !viewport.isEmpty else { return false }
        let endsBelowViewportTop = footerFrame.maxY > viewport.minY
        let startsAboveViewportBottomPlusLead = footerFrame.minY < viewport.maxY + leadDistance
        return endsBelowViewportTop && startsAboveViewportBottomPlusLead
    }
}
