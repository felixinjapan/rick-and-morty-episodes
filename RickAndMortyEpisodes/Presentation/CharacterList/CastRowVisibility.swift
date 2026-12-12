import CoreGraphics

struct CastRowVisibility: Sendable {
    let minimumVisibleFraction: CGFloat

    init(minimumVisibleFraction: CGFloat = 0.5) {
        self.minimumVisibleFraction = minimumVisibleFraction
    }

    /// Both rectangles are in global coordinates. A row with no height is not laid out yet.
    func isVisible(
        _ rowFrame: CGRect,
        viewport: CGRect
    ) -> Bool {
        guard rowFrame.height > 0 else { return false }
        let visibleHeight = rowFrame.intersection(viewport).height
        return visibleHeight >= rowFrame.height * minimumVisibleFraction
    }
}
