import CoreGraphics

enum PortraitResult: Sendable {
    case image(CGImage)
    case unavailable
}

/// Loads a display-sized portrait, or returns `nil` if the load was cancelled.
typealias LoadThumbnail = @Sendable (CharacterDetails) async -> PortraitResult?
