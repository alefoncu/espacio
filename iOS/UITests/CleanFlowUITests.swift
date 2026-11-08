import XCTest

/// Drives the real flows in the simulator against its Photos library.
final class CleanFlowUITests: XCTestCase {
    private func launch(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = arguments
        addUIInterruptionMonitor(withDescription: "System alerts") { alert in
            for title in ["Delete", "Eliminar", "Allow Full Access", "Permitir acceso completo"] where alert.buttons[title].exists {
                alert.buttons[title].tap(); return true
            }
            return false
        }
        app.launch()
        return app
    }

    /// The Photos delete confirmation is a system alert (blue "Delete"/"Eliminar" button). It animates in, so a tap can be
    /// swallowed: keep tapping until the alert is gone.
    private func confirmSystemDelete(_ app: XCUIApplication, timeout: TimeInterval = 30) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(timeout)
        var tapped = false
        while Date() < deadline {
            var found = false
            for candidate in [springboard, app] {
                for title in ["Delete", "Eliminar"] {
                    let button = candidate.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
                    if button.exists { found = true; if button.isHittable { button.tap() }; break }
                }
                if found { break }
            }
            if found { tapped = true; Thread.sleep(forTimeInterval: 1.5) }
            else if tapped { return }
            else { Thread.sleep(forTimeInterval: 0.5) }
        }
    }

    func testCleanFlowMovesFirstGroupToRecentlyDeleted() {
        let app = launch(["-largeVideoMB", "5000"])
        XCTAssertTrue(app.buttons["LIMPIAR"].waitForExistence(timeout: 20))
        app.buttons["LIMPIAR"].tap()

        XCTAssertTrue(app.navigationBars["Revisión"].waitForExistence(timeout: 120), "review sheet should appear")
        app.buttons["Todos"].firstMatch.tap()
        let move = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mover'")).firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        app.buttons["Mover a Eliminados recientemente"].tap()
        confirmSystemDelete(app)

        XCTAssertTrue(app.staticTexts["Hecho"].waitForExistence(timeout: 30), "home should report the finished cleaning")
        XCTAssertTrue(app.staticTexts["Última limpieza"].exists)
    }

    func testKeepAllDeletesNothing() {
        let app = launch(["-largeVideoMB", "5000"])
        XCTAssertTrue(app.buttons["LIMPIAR"].waitForExistence(timeout: 20))
        app.buttons["LIMPIAR"].tap()
        guard app.navigationBars["Revisión"].waitForExistence(timeout: 120) else { return } // nothing left to review
        app.buttons["Conservar todo"].tap()
        XCTAssertTrue(app.staticTexts["Todo se queda como está"].waitForExistence(timeout: 10))
    }

    func testCompressVideoReportsNetSaving() {
        let app = launch(["-largeVideoMB", "10"])
        XCTAssertTrue(app.buttons["LIMPIAR"].waitForExistence(timeout: 20))
        app.buttons["LIMPIAR"].tap()
        if app.navigationBars["Revisión"].waitForExistence(timeout: 120) { app.buttons["Cerrar"].tap() }
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Optimizar fotos y vídeos'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 120), "compress card should be offered for the heavy video")
        card.tap()
        app.buttons["Seleccionar todo"].tap()
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Optimizar '")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        app.buttons["Optimizar"].tap()
        confirmSystemDelete(app, timeout: 420) // exporting video on the simulator's CPU takes minutes
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ahorro neto'")).firstMatch.waitForExistence(timeout: 60),
                      "result card should report the net saving")
    }
}
