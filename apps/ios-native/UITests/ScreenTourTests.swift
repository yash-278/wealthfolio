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

        // A bank account first, from the welcome card: everyday money lives there.
        app.buttons["Add account"].firstMatch.tap(); capture("New account")
        account("Tour bank", type: "Cash")

        // Add in seconds: money in, two spends at the same place (the second should remember its category), then a purchase.
        cash("Received", keys: ["5", "0", "0", "0", "0", "0"], payee: nil, pick: ["Employ", "Salary"], shot: "Received")
        cash("Spent", keys: ["4", "5", "0"], payee: "Corner cafe", pick: ["Food", "Coffee"], shot: "Spent")
        // Same place again: last time's subcategory should be one tap away.
        cash("Spent", keys: ["1", "2", "0"], payee: "Corner cafe", pick: ["Coffee"], shot: "Spent again")
        // Search reaches subcategories, and can create what is missing.
        cash("Spent", keys: ["2", "9", "9"], payee: nil, search: "Subs", pick: ["Subscriptions"], shot: "Spent search")
        cash("Spent", keys: ["8", "0", "0"], payee: nil, search: "Pet care", pick: ["Create"], confirm: "Create and save", shot: "Spent create")

        // A brokerage account, then money moved into it and a purchase from it.
        app.buttons["Portfolio"].tap()
        app.buttons["Accounts"].firstMatch.tap()
        app.buttons["Add account"].firstMatch.tap()
        account("Tour broker", type: nil)
        app.buttons["Today"].tap()
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["Moved"].waitForExistence(timeout: 5))
        app.buttons["Moved"].tap()
        for key in ["2", "0", "0", "0", "0", "0"] { app.buttons[key].tap() }
        capture("Move money")
        app.buttons["Save"].tap()
        if app.buttons["Done"].waitForExistence(timeout: 30) { capture("Moved done"); app.buttons["Done"].tap() }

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

    private func account(_ title: String, type: String?) {
        let name = app.textFields["Account name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText(title)
        if let type {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Type'")).firstMatch.tap()
            app.buttons[type].firstMatch.tap()
        }
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 15))
    }
    private func cash(_ intent: String, keys: [String], payee: String?, search: String? = nil, pick: [String], confirm: String? = nil, shot: String) {
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons[intent].waitForExistence(timeout: 5), intent)
        app.buttons[intent].tap()
        for key in keys { app.buttons[key].tap() }
        capture(shot + " amount")
        app.buttons["Next"].tap()
        let enable = app.buttons["Turn on for this account"]
        if enable.waitForExistence(timeout: 3) { capture(shot + " tracking off"); enable.tap() }
        if let payee {
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(payee + "\n")
        }
        if let search {
            let field = app.textFields["Search categories"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(search + "\n")
        }
        for (index, label) in pick.enumerated() {
            let tile = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            XCTAssertTrue(tile.waitForExistence(timeout: 10), label)
            capture(shot + " pick \(index + 1)")
            tile.tap()
        }
        if let confirm { XCTAssertTrue(app.buttons[confirm].waitForExistence(timeout: 5)); app.buttons[confirm].tap() }
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 30))
        capture(shot + " done")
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
