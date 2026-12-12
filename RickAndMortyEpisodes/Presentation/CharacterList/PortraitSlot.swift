import Observation

/// One slot per portrait URL, so a finished portrait redraws only the rows showing it.
@MainActor
@Observable
final class PortraitSlot {
    var phase: CharacterPortraitPhase = .loading
}
