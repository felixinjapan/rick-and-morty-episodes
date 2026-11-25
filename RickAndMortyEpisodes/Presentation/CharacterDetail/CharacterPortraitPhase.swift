import CoreGraphics

enum CharacterPortraitPhase {
    case loading
    case loaded(CGImage)
    case failed
}
