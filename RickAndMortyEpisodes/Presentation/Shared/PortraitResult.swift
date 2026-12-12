import CoreGraphics

enum PortraitResult: Sendable {
    case image(CGImage)
    case unavailable
}

/// Returns `nil` if the load was cancelled.
typealias LoadThumbnail = @Sendable (CharacterDetails) async -> PortraitResult?
