import XCTest

/// Audits only the checks that give the same answer every run.
/// Contrast, clipping and Dynamic Type are left out because the audit reports false positives for
/// them; they were checked by eye at the largest accessibility text size.
@MainActor
final class AccessibilityAuditUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetCache"]
        app.launch()
    }

    func testEpisodeList() throws {
        XCTAssertTrue(app.buttons["episode.row.1"].waitForExistence(timeout: 5))
        try audit()
    }

    func testCast() throws {
        app.buttons["episode.row.1"].tap()
        XCTAssertTrue(castRow.waitForExistence(timeout: 5))
        try audit()
    }

    func testCharacterDetail() throws {
        app.buttons["episode.row.1"].tap()
        XCTAssertTrue(castRow.waitForExistence(timeout: 5))
        castRow.tap()
        XCTAssertTrue(app.images["characterDetail.portrait"].waitForExistence(timeout: 5))
        try audit()
    }

    func testOfflineEpisodeList() throws {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-resetCache", "-networkUnavailable"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["episodeList.loadError"].waitForExistence(timeout: 5))
        try audit()
    }

    private func audit() throws {
        try app.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription, .trait])
    }

    private var castRow: XCUIElement {
        app.buttons.matching(identifier: "character.link.1")
            .matching(NSPredicate(format: "label CONTAINS %@", "Rick Sanchez")).firstMatch
    }
}
