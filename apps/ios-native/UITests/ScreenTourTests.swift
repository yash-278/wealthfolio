import XCTest

// Walks the main journeys on a fresh install and attaches a screenshot of each step.
final class ScreenTourTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        app.launch()
    }

    func testTour() {
        let start = app.buttons["Continue"]
        if start.waitForExistence(timeout: 20) { capture("Setup"); start.tap() }
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 30))
        capture("Today empty")

        // First account, from the welcome card.
        app.buttons["Add account"].firstMatch.tap(); capture("New account")
        let name = app.textFields["Account name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Tour account")
        app.buttons["Save"].tap()

        // Add in seconds: cash first, then a purchase.
        add("Added cash", keys: ["5", "0", "0", "0", "0", "0"], shot: "Add cash")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["Bought"].waitForExistence(timeout: 5)); capture("What happened")
        app.buttons["Bought"].tap()
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("AAPL")
        let result = app.buttons.containing(NSPredicate(format: "label CONTAINS 'AAPL'")).firstMatch
        if result.waitForExistence(timeout: 15) {
            capture("Pick asset"); result.tap()
            for key in ["1", "0"] { app.buttons[key].tap() }
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Price each'")).firstMatch.tap()
            for key in ["2", "0", "0"] { app.buttons[key].tap() }
            capture("Keypad")
            app.buttons["Save"].tap()
            if app.buttons["Done"].waitForExistence(timeout: 30) { Thread.sleep(forTimeInterval: 4); capture("Impact"); app.buttons["Done"].tap() }
        } else { app.buttons["Close"].firstMatch.tap() }

        Thread.sleep(forTimeInterval: 3)
        capture("Today")
        app.swipeUp(); capture("Today lower"); app.swipeDown()

        app.buttons["Portfolio"].tap(); capture("Holdings")
        let holding = app.buttons.containing(NSPredicate(format: "label CONTAINS 'AAPL'")).firstMatch
        if holding.waitForExistence(timeout: 5) { holding.tap(); capture("Holding"); back() }
        // The sections are pages: swipe through them, then jump back with the switcher.
        app.swipeLeft(); capture("Activity")
        app.swipeLeft(); capture("Accounts")
        app.buttons["Holdings"].firstMatch.tap(); capture("Holdings again")

        app.buttons["Plan"].tap(); capture("Plan")
        app.buttons["Ask"].tap(); capture("Ask")

        app.buttons["Today"].tap()
        app.buttons["Settings"].firstMatch.tap(); capture("More")
        app.swipeUp()  // the last rows sit behind the bottom bar until scrolled
        open("Settings"); capture("Settings")
        app.staticTexts["Appearance and theme"].tap(); capture("Appearance")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Dusk'")).firstMatch.tap()
        back(); back(); back(); capture("Today in Dusk")
    }

    private func add(_ intent: String, keys: [String], shot: String) {
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons[intent].waitForExistence(timeout: 5), intent)
        app.buttons[intent].tap()
        for key in keys { app.buttons[key].tap() }
        capture(shot)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 30))
        capture(shot + " impact")
        app.buttons["Done"].tap()
    }
    private func open(_ title: String) {
        let target = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), title)
        target.tap()
    }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }
    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
