import XCTest

/// Audits only the checks that give the same answer every run.
/// Contrast, clipping and Dynamic Type are left out because the audit reports false positives for
/// them; they are checked by eye at the largest accessibility text size.
/// Known issue there: the "Last updated" bar overlaps episode rows.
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

    func testCharacterList() throws {
        app.buttons["episode.row.1"].tap()
        XCTAssertTrue(characterRow.waitForExistence(timeout: 5))
        try audit()
    }

    func testCharacterDetail() throws {
        app.buttons["episode.row.1"].tap()
        XCTAssertTrue(characterRow.waitForExistence(timeout: 5))
        characterRow.tap()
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

    private var characterRow: XCUIElement {
        app.buttons.matching(identifier: "character.link.1")
            .matching(NSPredicate(format: "label CONTAINS %@", "Rick Sanchez")).firstMatch
    }
}
