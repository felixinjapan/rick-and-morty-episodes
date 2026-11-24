import CoreGraphics

/// Decides when a cast row counts as visible: at least half of its height is on screen, so a row
/// that only peeks in at an edge doesn't count. The visible rows are what `CastChunkPlanner` plans
/// loading from. It only compares two rectangles, so it has no state and is easy to test on its own.
struct CastRowVisibility: Sendable {
    /// The share of the row's height that must be on screen.
    let minimumVisibleFraction: CGFloat

    init(minimumVisibleFraction: CGFloat = 0.5) {
        self.minimumVisibleFraction = minimumVisibleFraction
    }

    /// Whether enough of the row is inside the viewport. Both rectangles are in global coordinates.
    /// A row with no height is not laid out yet, which is never visible.
    func isVisible(_ rowFrame: CGRect, viewport: CGRect) -> Bool {
        guard rowFrame.height > 0 else { return false }
        let visibleHeight = rowFrame.intersection(viewport).height
        return visibleHeight >= rowFrame.height * minimumVisibleFraction
    }
}
