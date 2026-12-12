import XCTest

@MainActor
final class DelayedEpisodeFeedUITests: XCTestCase {
    func testEmptyCharacterListShowsNoLoadingRows() {
        let app = launchEdgeCases(episodeID: 2)
        XCTAssertTrue(app.staticTexts["No Characters"].exists)
        XCTAssertFalse(app.progressIndicators.firstMatch.exists)
    }

    func testMixedCharacterListKeepsOrderAndHandlesMissingDetailsAndCorruptPortrait() {
        let app = launchEdgeCases(episodeID: 3)
        let missing = app.buttons["character.link.9002"]
        let corrupt = app.buttons["character.link.9001"]
        let unicode = app.buttons["character.link.9003"]

        XCTAssertTrue(corrupt.waitForExistence(timeout: 5))
        XCTAssertTrue(missing.waitForExistence(timeout: 5))
        XCTAssertTrue(missing.label.contains("Couldn't load. Tap to try again"))
        XCTAssertTrue(corrupt.label.contains("Endless Character 9001"))
        XCTAssertLessThan(missing.frame.minY, corrupt.frame.minY)
        XCTAssertTrue(unicode.waitForExistence(timeout: 5))
        XCTAssertTrue(unicode.label.contains("偏遠太空站 🛸"))
        XCTAssertEqual(app.buttons.matching(identifier: "character.link.9003").count, 1)
        XCTAssertTrue(app.staticTexts["3 characters"].exists)

        corrupt.tap()
        XCTAssertTrue(app.images["characterDetail.portraitUnavailable"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.progressIndicators["characterDetail.portraitLoading"].exists)
    }

    func testMissingCharacterShowsDetailError() {
        let app = launchEdgeCases(episodeID: 3)
        let missing = app.buttons["character.link.9002"]
        XCTAssertTrue(missing.waitForExistence(timeout: 5))
        missing.tap()
        XCTAssertTrue(app.descendants(matching: .any)["characterDetail.loadError"].waitForExistence(timeout: 5))
    }

    func testReopeningCharacterListRecoversFromFailedBatch() {
        let app = launchEdgeCases(episodeID: 4)
        let row = app.buttons["character.link.9004"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Couldn't load. Tap to try again"))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["episode.row.4"].tap()
        XCTAssertTrue(app.staticTexts["Endless Character 9004"].waitForExistence(timeout: 5))
    }

    func testRetryRecoversFailedRowsWithoutScrolling() {
        let app = launchEdgeCases(episodeID: 4)
        let row = app.buttons["character.link.9004"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Couldn't load. Tap to try again"))

        let retry = app.buttons["characterList.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()

        XCTAssertTrue(app.staticTexts["Endless Character 9004"].waitForExistence(timeout: 5))
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
    }

    private func launchEdgeCases(episodeID: Int) -> XCUIApplication {
        let app = launch(opening: episodeID, arguments: ["-characterEdgeCases"])
        XCTAssertTrue(app.navigationBars["Characters"].waitForExistence(timeout: 5))
        return app
    }

    func testFastScrollingLoadsAnEndlessCharacterList() {
        let app = launch(opening: 1, arguments: ["-endlessCharacters"])
        XCTAssertTrue(app.navigationBars["Characters"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Episode 1"].exists)

        for _ in 0..<4 {
            app.swipeUp(velocity: XCUIGestureVelocity(rawValue: 8_000))
        }

        let loadedRows = app.buttons.matching(NSPredicate(
            format: "identifier MATCHES %@ AND label BEGINSWITH %@",
            "character\\.link\\.[1-9][0-9]{2,}",
            "Endless Character "
        ))
        XCTAssertTrue(loadedRows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(loadedRows.allElementsBoundByIndex.contains { $0.isHittable })
    }

    func testEndlessCharacterListFillsInAsYouScroll() {
        let app = launch(opening: 1, arguments: ["-endlessCharacters"])
        XCTAssertTrue(app.staticTexts["Endless Character 1"].waitForExistence(timeout: 5))

        // Row 101 is in the third request.
        // The prefetch usually asks for it before the row scrolls in. This only checks that it loads,
        // not how quickly.
        let loading = app.descendants(matching: .any)["characterList.loading.101"]
        let loaded = app.buttons["character.link.101"]
        for _ in 0..<40 where !(loading.exists || loaded.exists) {
            app.swipeUp()
        }
        XCTAssertTrue(loaded.waitForExistence(timeout: 5))
        XCTAssertTrue(loaded.label.contains("Endless Character 101"))
    }

    func testShowsCharacterIDsBeforeCharactersLoad() {
        let app = launch(opening: 1)

        let loading = app.buttons["characterList.loading.1"]
        XCTAssertTrue(loading.waitForExistence(timeout: 5))
        XCTAssertTrue(loading.label.contains("Character #1"))
        XCTAssertTrue(loading.isHittable)

        let loaded = app.buttons["character.link.1"]
        XCTAssertTrue(loaded.waitForExistence(timeout: 5))
        XCTAssertTrue(loaded.label.contains("Rick Sanchez"))
        XCTAssertFalse(loading.exists)
    }

    func testFastScrollingAndRetryInLongDelayedFeed() {
        let app = launch()

        let retry = app.buttons["Retry"]
        for _ in 0..<12 {
            // A fling can reach the page boundary before its delayed request finishes.
            if retry.wait(for: \.isHittable, toEqual: true, timeout: 1) { break }
            app.swipeUp(velocity: XCUIGestureVelocity(rawValue: 8_000))
        }
        XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["episode.row.36"].isHittable)
        XCTAssertFalse(app.buttons["episode.row.37"].exists)
        retry.tap()
        XCTAssertTrue(app.buttons["episode.row.37"].waitForExistence(timeout: 5))
        // Stay at the page boundary long enough for a second delayed request to complete.
        RunLoop.current.run(until: Date.now.addingTimeInterval(3))
        XCTAssertTrue(
            app.buttons["episode.row.36"].isHittable, "Appending a page should keep the previous rows in view"
        )

        let laterEpisodes = app.buttons.matching(
            NSPredicate(format: "identifier MATCHES %@", "episode\\.row\\.(9[0-9]|[1-9][0-9]{2,})")
        )
        let lastUpdated = app.staticTexts["episodeList.lastUpdated"]
        var target: XCUIElement?
        for _ in 0..<24 {
            // A partly visible row can report as hittable behind a toolbar.
            let top = app.navigationBars["Episodes"].frame.maxY
            let bottom = lastUpdated.frame.minY
            target = laterEpisodes.allElementsBoundByIndex.first {
                $0.isHittable && $0.frame.minY >= top && $0.frame.maxY < bottom
            }
            if target != nil { break }
            app.swipeUp(velocity: XCUIGestureVelocity(rawValue: 8_000))
        }
        guard let target else {
            XCTFail("Fast scrolling did not reach episode 90 or later")
            return
        }
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(app.staticTexts["episodeList.endOfList"].exists)
        XCTAssertTrue(lastUpdated.exists)

        let episodeID = target.identifier.dropFirst("episode.row.".count)
        target.tap()
        XCTAssertTrue(app.navigationBars["Characters"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Episode \(episodeID)"].exists)
    }

    private func launch(
        opening episodeID: Int? = nil,
        arguments: [String] = []
    ) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetCache", "-delayedEpisodeFeed"] + arguments
        app.launch()
        let episode = app.buttons["episode.row.\(episodeID ?? 1)"]
        XCTAssertTrue(episode.waitForExistence(timeout: 8))
        if episodeID != nil { episode.tap() }
        return app
    }
}
