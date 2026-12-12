import Foundation

struct AppConfiguration: Sendable {
    let apiBaseURL: URL
    let freshnessInterval: TimeInterval
    let characterMaxAge: TimeInterval
    /// Short timeouts suit a small JSON API; the 60 s default would leave a spinner up too long.
    let requestTimeout: TimeInterval
    let resourceTimeout: TimeInterval

    static let production = AppConfiguration(
        apiBaseURL: URL(string: "https://rickandmortyapi.com/api")!,
        freshnessInterval: .hours(12),
        characterMaxAge: .days(30),
        requestTimeout: .seconds(15),
        resourceTimeout: .seconds(30)
    )
}
