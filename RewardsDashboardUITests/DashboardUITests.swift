import XCTest
import UIKit

/// End-to-end checks exercise the same native controls used on the iPhone.
@MainActor
class DashboardUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        if let testRun, testRun.failureCount > 0, app != nil { attachScreenshot("Failure-\(name)") }
        app?.terminate()
        app = nil
    }

    func launch(_ arguments: [String] = ["-reference-reset", "-reference-month", "3"]) {
        var launchArguments = arguments
        if !arguments.contains("-reference-date") && !arguments.contains("-reference-reset") {
            launchArguments += ["-reference-date", "2026-11-02", "-reference-today", "2026-11-04"]
        }
        app.launchArguments = launchArguments
        app.launchEnvironment["AppleLanguages"] = "(fr)"
        app.launchEnvironment["AppleLocale"] = "fr_FR"
        app.launch()
        XCTAssertTrue(element("dashboardMenu").waitForExistence(timeout: 8), "Dashboard must finish launching")
    }

    func element(_ identifier: String) -> XCUIElement {
        // SwiftUI can expose both a row container and its real control with the
        // same identifier. Prefer the visible interactive control, especially
        // while outgoing navigation pages remain in the transition hierarchy.
        let buttons = app.buttons.matching(identifier: identifier).allElementsBoundByIndex
        if let visible = buttons.first(where: { $0.exists && $0.isHittable }) { return visible }
        if buttons.count == 1 { return buttons[0] }
        let fields = app.textFields.matching(identifier: identifier).allElementsBoundByIndex
        if let visible = fields.first(where: { $0.exists && $0.isHittable }) { return visible }
        if fields.count == 1 { return fields[0] }
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func assertTotal(_ amount: String, file: StaticString = #filePath, line: UInt = #line) {
        assertText(amount, in: element("rewardTotal"), file: file, line: line)
    }

    func assertText(_ text: String, in element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate { _, _ in
            guard element.exists else { return false }
            if element.label.contains(text) { return true }
            return element.descendants(matching: .any).allElementsBoundByIndex.contains { $0.label.contains(text) }
        }
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 12)
        XCTAssertEqual(result, .completed, "Expected ‘\(text)’ in \(element.identifier)", file: file, line: line)
    }

    func assertDisappeared(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 12), .completed, "Control should dismiss", file: file, line: line)
    }

    func tapBar(_ index: Int, yearly: Bool = false) {
        let bar = element("reward-bar-\(index)")
        if bar.exists && bar.isHittable {
            bar.press(forDuration: 0.1)
        } else {
            // Canvas bars have full-height accessibility targets. This measured
            // coordinate also exercises touch inspection if UIKit flattens them.
            let chart = element("reward-chart")
            XCTAssertTrue(chart.waitForExistence(timeout: 3))
            let count: CGFloat = yearly ? 12 : 31
            let left: CGFloat = yearly ? 22.666667 : 13
            let x = (left + (CGFloat(index) - 0.5) * (372 - left) / count) / 372
            chart.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.30)).press(forDuration: 0.1)
        }
    }

    func openCalendar() {
        let custom = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Personnalisé")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 3))
        custom.press(forDuration: 0.1)
        XCTAssertTrue(element("confirmDateRange").waitForExistence(timeout: 3))
    }

    func openDebug() {
        let arrow = element("dashboardBackDebug")
        XCTAssertTrue(arrow.waitForExistence(timeout: 3))
        arrow.press(forDuration: 0.1)
        XCTAssertTrue(element("debugDone").waitForExistence(timeout: 4))
        XCTAssertTrue(element("debugForm").exists)
    }

    func openDebugSubpage(_ identifier: String) {
        let target = element(identifier)
        for _ in 0..<6 {
            if target.exists && target.isHittable { break }
            element("debugForm").swipeUp()
        }
        XCTAssertTrue(target.exists && target.isHittable, "Debug route \(identifier) must remain reachable")
        target.tap()
    }

    func replaceMoneyAndSave(_ value: String) {
        let field = element("debugMoneyInput")
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        let current = field.value as? String ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.1)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + value)
        let save = element("debugMoneySave")
        XCTAssertTrue(save.isEnabled)
        save.press(forDuration: 0.1)
        assertDisappeared(field)
    }

    func closeDebug() {
        for _ in 0..<5 {
            let done = element("debugDone")
            if done.exists && done.isHittable {
                done.press(forDuration: 0.1)
                assertDisappeared(done)
                return
            }
            let back = app.navigationBars.firstMatch.buttons.firstMatch
            XCTAssertTrue(back.exists && back.isHittable, "A debug subpage must retain its return navigation")
            back.press(forDuration: 0.1)
        }
        XCTFail("The debug editor must return to the dashboard")
    }

    func attachScreenshot(_ title: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
final class DashboardUITests: DashboardUITestCase {
    func testOriginalModeTracksVerticalPressesInsideTheSameBar() {
        launch()
        let chart = element("reward-chart")
        func press(_ y: CGFloat) {
            chart.coordinate(withNormalizedOffset: CGVector(dx: 18.666667 / 372, dy: y / 186)).tap()
        }
        press(75.5)
        let title = app.staticTexts["1 mars"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        let first = title.frame.minY
        press(119.5)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            title.exists && abs(title.frame.minY - first - 44) < 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 4), .completed)
        assertTotal("34.18")
        assertText("€3.86", in: element("reward-tooltip"))
        attachScreenshot("Original-Mode-Vertical-Inspection")
    }

    func testLiveCalendarAndPinnedDateUseTheSameOriginalChartPixels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
        let components = calendar.dateComponents([.year, .month, .day], from: yesterday)
        let day = String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
        func chartImage(_ extra: [String]) -> Data {
            app = XCUIApplication()
            app.launchArguments = ["-studio-profile", "original", "-studio-reset", "-studio-welcome-hidden"] + extra
            app.launch()
            XCTAssertTrue(element("dashboardMenu").waitForExistence(timeout: 8))
            // Let the first active-scene calendar refresh finish before a tap.
            assertText("Dernière mise à jour", in: app)
            Thread.sleep(forTimeInterval: 0.3)
            app.buttons["Par an"].tap()
            XCTAssertTrue(app.staticTexts["Total des récompenses"].waitForExistence(timeout: 4))
            assertTotal("510.83")
            assertText("126.89", in: element("reward-bar-4"))
            let chart = element("reward-chart")
            chart.coordinate(withNormalizedOffset: CGVector(dx: 42.0 / 372.0, dy: 76.0 / 186.0)).tap()
            XCTAssertTrue(app.staticTexts["janv. 2026"].firstMatch.waitForExistence(timeout: 4))
            Thread.sleep(forTimeInterval: 0.35)
            return chart.screenshot().pngRepresentation
        }
        let pinned = chartImage(["-reference-date", day])
        app.terminate()
        let live = chartImage([])
        let pinnedPixels = UIImage(data: pinned)?.cgImage?.dataProvider?.data as Data?
        let livePixels = UIImage(data: live)?.cgImage?.dataProvider?.data as Data?
        XCTAssertNotNil(pinnedPixels)
        XCTAssertEqual(pinnedPixels, livePixels, "Date selection must not change the chart renderer or gesture placement")
    }

    func testLiveDateUsesYesterdayAndSurvivesRelaunch() {
        app.launchArguments = ["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden"]
        app.launch()
        XCTAssertTrue(element("dashboardMenu").waitForExistence(timeout: 10))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
        let parts = calendar.dateComponents([.year, .month, .day], from: yesterday)
        let months = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
        let shortDate = "\(parts.day!) \(months[parts.month! - 1])"
        assertText("Dernière mise à jour : " + shortDate, in: app)
        assertText("1 \(months[parts.month! - 1]) \(parts.year!) - \(shortDate) \(parts.year!)", in: app)
        attachScreenshot("Live-Date-Native-Status-Bar")
        app.terminate()
        app.launchArguments = ["-studio-welcome-hidden"]
        app.launch()
        assertText("Dernière mise à jour : " + shortDate, in: app)
    }

    func testMonthlyAndAnnualViewsRecomputeTheDisplayedAmounts() {
        launch()
        assertTotal("34.18")
        assertText("€7.51", in: app)
        app.buttons["Par an"].tap()
        assertTotal("510.83")
        assertText("€69.82", in: app)
        assertText("€441.01", in: app)
        let april = element("reward-bar-4")
        assertText("€126.89", in: april)
        XCTAssertTrue(element("reward-tooltip").waitForExistence(timeout: 4))
        element("reward-chart").coordinate(withNormalizedOffset: CGVector(dx: 240.0 / 372, dy: 178.0 / 186)).tap()
        assertDisappeared(element("reward-tooltip"))
        attachScreenshot("Interactive-Annual")
        app.buttons["Par mois"].tap()
        assertTotal("34.18")
    }

    func testCreatorPeriodPresentationFinishesAndCachedReturnKeepsValues() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden"])
        assertTotal("100.31")
        app.buttons["Par an"].tap()
        assertTotal("2,204.61")
        tapBar(10, yearly: true)
        assertText("1,942.84", in: element("reward-tooltip"))
        app.buttons["Par mois"].tap()
        assertTotal("100.31")
        tapBar(2)
        assertText("42.14", in: element("reward-tooltip"))
    }

    func testAutomaticMonthlyPanelReturnsToTheRecordedHeightAfterAnAnnualVisit() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden", "-reference-tooltip", "2"])
        func checkPlacement() {
            let title = app.staticTexts["2 nov."].firstMatch
            let chart = element("reward-chart")
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard title.exists, chart.exists else { return false }
                let relativeY = title.frame.minY - chart.frame.minY
                return relativeY > 50 && relativeY < 70
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        }
        checkPlacement()
        app.buttons["Par an"].tap()
        assertTotal("2,204.61")
        XCTAssertTrue(app.staticTexts["oct. 2026"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Par mois"].tap()
        assertTotal("100.31")
        checkPlacement()
        assertText("42.14", in: element("reward-tooltip"))
        attachScreenshot("Automatic-November-Panel-After-Annual")
    }


    func testTooltipFollowsTheExactPressAndDismissesOutsideThePlot() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden", "-reference-year"])
        let chart = element("reward-chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        let origin = chart.frame.origin
        func coordinate(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: origin.x + x, dy: origin.y + y))
        }
        func touch(_ x: CGFloat, _ y: CGFloat) { coordinate(x, y).tap() }
        touch(42.333333, 76)
        let title = app.staticTexts["janv. 2026"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        let firstReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(title.frame.minX - 93.666666) < 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [firstReady], timeout: 3), .completed)
        let first = title.frame
        touch(46.333333, 120)
        let secondReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(title.frame.minX - first.minX - 4) < 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [secondReady], timeout: 3), .completed)
        let second = title.frame
        XCTAssertEqual(second.minX - first.minX, 4, accuracy: 1)
        XCTAssertEqual(second.minY - first.minY, 44, accuracy: 1)
        let totalY = element("rewardTotal").frame.minY
        coordinate(46.333333, 70).press(forDuration: 0.05, thenDragTo: coordinate(46.333333, 140))
        XCTAssertEqual(element("rewardTotal").frame.minY, totalY, accuracy: 1, "Inspection inside the plot must not scroll the page")
        assertText("janv. 2026", in: element("reward-tooltip"))
        element("dashboardMenu").tap()
        XCTAssertTrue(element("closeSettings").waitForExistence(timeout: 3))
        element("closeSettings").tap()
        assertDisappeared(element("closeSettings"))
        assertText("janv. 2026", in: element("reward-tooltip"))
        coordinate(240, 178).tap()
        assertDisappeared(element("reward-tooltip"))
        assertTotal("2,204.61")

        // Reopen through real chart input after the native outside dismissal.
        // This checks restored visibility/AX and the final anchor, not timing.
        coordinate(46.333333, 120).tap()
        let reopened = element("reward-tooltip")
        assertText("janv. 2026", in: reopened)
        XCTAssertEqual(reopened.label, element("reward-bar-1").label)
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard title.exists else { return false }
            return abs(title.frame.minX - second.minX) <= 1
                && abs(title.frame.minY - second.minY) <= 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 3), .completed,
                       "Inspection must reopen at the same press anchor after dismissal")
        assertTotal("2,204.61")
        attachScreenshot("Tooltip-Reopened-After-Outside-Dismissal")

        // Exercise native delivery across categories while the finger remains
        // down, then release and return to the original exact touch anchor.
        let seventh = element("reward-bar-7")
        let targetX = seventh.frame.midX - origin.x
        coordinate(46.333333, 120).press(forDuration: 0.05,
            thenDragTo: coordinate(targetX, 120))
        XCTAssertEqual(element("reward-tooltip").label, seventh.label)
        coordinate(46.333333, 120).tap()
        assertText("janv. 2026", in: element("reward-tooltip"))
        let returnedAfterDrag = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard title.exists else { return false }
            return abs(title.frame.minX - second.minX) <= 1
                && abs(title.frame.minY - second.minY) <= 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedAfterDrag], timeout: 3), .completed)
        assertTotal("2,204.61")
    }

    func testTooltipChoosesTheSideUsingThePressAndTheContainingCard() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden"])
        let chart = element("reward-chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 158.666667 / 372, dy: 91.0 / 186)).tap()
        let right = app.staticTexts["12 nov."].firstMatch
        XCTAssertTrue(right.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(right.frame.minX, 195)
        // Native17 adds12pt of containing-card width; cross its actual fit boundary.
        let chartWidth = app.frame.width - 56
        let flipX = chartWidth + 16 - 211.333333 - 14 + 0.666667
        // Inspection can expand the chart's accessibility union; keep the same canvas origin.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 28 + flipX, dy: chart.frame.minY + 92)).tap()
        let left = app.staticTexts["13 nov."].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 3))
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in left.frame.minX < 30 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 3), .completed)
        assertTotal("100.31")
    }


    func testTooltipUsesTheSameTouchAnchorOnThePerformancePage() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden"])
        let chart = element("reward-chart")
        chart.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 80)).tap()
        let mainTitle = app.staticTexts["2 nov."].firstMatch
        XCTAssertTrue(mainTitle.waitForExistence(timeout: 3))
        let mainReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(mainTitle.frame.minX - chart.frame.minX - 63.333333) < 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mainReady], timeout: 3), .completed)
        let relativeMain = CGPoint(x: mainTitle.frame.minX - chart.frame.minX,
                                   y: mainTitle.frame.minY - chart.frame.minY)
        app.buttons["Voir les performances"].firstMatch.tap()
        let page = element("studioPerformancePage")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(element("performanceRewardTotal").waitForExistence(timeout: 5))
        let performanceChart = element("reward-chart")
        XCTAssertTrue(performanceChart.waitForExistence(timeout: 5))
        performanceChart.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 80)).tap()
        let performanceTitle = app.staticTexts["2 nov."].firstMatch
        XCTAssertTrue(performanceTitle.waitForExistence(timeout: 3))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(performanceTitle.frame.minX - performanceChart.frame.minX - relativeMain.x) < 1
            && abs(performanceTitle.frame.minY - performanceChart.frame.minY - relativeMain.y) < 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    func testTouchingABarShowsTheMatchingBreakdown() {
        launch()
        element("reward-chart").coordinate(withNormalizedOffset: CGVector(dx: 18.666667 / 372, dy: 75.5 / 186)).tap()
        let tooltip = element("reward-tooltip")
        XCTAssertTrue(tooltip.waitForExistence(timeout: 3))
        assertText("1 mars", in: tooltip)
        assertText("€3.86", in: tooltip)
        assertText("€0.86", in: tooltip)
        assertText("€3.00", in: tooltip)
        attachScreenshot("Interactive-March-Day1")
    }

    func testMonthPickerConfirmsAndReturnsToDashboard() {
        launch()
        element("selectPeriod").press(forDuration: 0.1)
        let confirm = element("confirmMonth")
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(element("monthPicker").exists)
        assertText("Sélectionne un mois", in: app)
        attachScreenshot("Interactive-MonthPicker")
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertTotal("34.18")
        assertText("1 mars 2026 - 31 mars 2026", in: app)
    }

    func testSevenDayCalendarPresetRequiresSelectionAndConfirmsInclusiveRange() {
        launch()
        openCalendar()
        let confirm = element("confirmDateRange")
        XCTAssertFalse(confirm.isEnabled, "An empty range cannot be confirmed")
        element("datePreset-7").press(forDuration: 0.1)
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertTrue(element("calendar-2026-10-23").exists)
        XCTAssertTrue(element("calendar-2026-10-29").exists)
        attachScreenshot("Interactive-Calendar-7Days")
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertText("23 oct. 2026 - 29 oct. 2026", in: app)
        assertTotal("0.00")
    }

    func testThirtyDayCalendarPresetUpdatesTheDisplayedRange() {
        launch()
        openCalendar()
        element("datePreset-30").press(forDuration: 0.1)
        let confirm = element("confirmDateRange")
        XCTAssertTrue(confirm.isEnabled)
        attachScreenshot("Interactive-Calendar-30Days")
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertText("30 sept. 2026 - 29 oct. 2026", in: app)
        assertTotal("0.00")
    }

    func testAllDatesPresetIncludesTheCreatorAccountCompleteHistory() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden"])
        openCalendar()
        let allDates = element("datePreset-all")
        XCTAssertTrue(allDates.waitForExistence(timeout: 3))
        allDates.press(forDuration: 0.1)
        let confirm = element("confirmDateRange")
        XCTAssertTrue(confirm.isEnabled)
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertTotal("2,304.92")
        assertText("1 sept. 2026 - 2 nov. 2026", in: app)
        attachScreenshot("Interactive-Creator-AllDates")
    }

    func testBackArrowOpensDebugAndKeepsTheCurrentValues() {
        launch()
        openDebug()
        assertText("Mode debug", in: app)
        let preview = element("debugGraphPreview")
        XCTAssertTrue(preview.exists && preview.isHittable)
        preview.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.35)).tap()
        attachScreenshot("Interactive-DebugEditor")
        openDebugSubpage("debugComposer")
        XCTAssertEqual(element("debugBulkStandard").value as? String, "7.51")
        XCTAssertEqual(element("debugBulkAdditional").value as? String, "26.67")
        // A staged composition and graph selection must never change saved amounts.
        let draft = element("debugBulkStandard")
        draft.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        draft.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "999.00")
        closeDebug()
        assertTotal("34.18")
        assertText("€3.86", in: element("reward-bar-1"))
    }

    func testEditingThePeriodTotalRecomputesTheGraphAndPreservesOtherMonths() {
        launch()
        openDebug()
        element("debugPeriod-total").press(forDuration: 0.1)
        replaceMoneyAndSave("100.00")
        closeDebug()
        assertTotal("100.00")
        let first = element("reward-bar-1")
        let second = element("reward-bar-2")
        XCTAssertTrue(first.exists && second.exists)
        let pattern = #"€[0-9]+\.[0-9]{2}"#
        let firstAmount = first.label.range(of: pattern, options: .regularExpression).map { String(first.label[$0]) }
        let secondAmount = second.label.range(of: pattern, options: .regularExpression).map { String(second.label[$0]) }
        XCTAssertNotNil(firstAmount)
        XCTAssertNotNil(secondAmount)
        XCTAssertNotEqual(firstAmount, secondAmount, "Changing the total must preserve the graph's nonuniform distribution")
        app.buttons["Par an"].tap()
        assertTotal("576.65") // 510.83 − 34.18 + 100; unrelated months are preserved.
        attachScreenshot("Interactive-Debug-PeriodTotal")
    }

    func testClosedAnnualDebugOmitsMaskedMonthsAndKeepsTheirMonthlyAmounts() {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden", "-reference-year"])
        assertTotal("2,204.61")
        openDebug()
        openDebugSubpage("debugAllBars")
        let form = element("debugAllBarsForm")
        XCTAssertTrue(form.waitForExistence(timeout: 4))
        let october = element("debug-standard-2026-10-01")
        for _ in 0..<8 {
            if october.exists && october.isHittable { break }
            form.swipeUp()
        }
        XCTAssertTrue(october.exists && october.isHittable)
        XCTAssertFalse(element("debug-standard-2026-11-01").exists)
        XCTAssertFalse(element("debug-standard-2026-12-01").exists)
        closeDebug()
        app.terminate()
        launch(["-studio-profile", "creator", "-studio-welcome-hidden", "-reference-month", "11"])
        assertTotal("100.31")
    }

    func testAnIndividualPaymentEditPersistsAndAppearsInTheDashboard() {
        launch()
        openDebug()
        openDebugSubpage("debugAllAmounts")
        let form = element("studioDebugForm")
        XCTAssertTrue(form.waitForExistence(timeout: 4))
        element("debugCategory-payments").tap()
        let payment = element("debugAmount-payment-2026-08")
        for _ in 0..<10 {
            if payment.exists && payment.isHittable { break }
            form.swipeUp()
        }
        XCTAssertTrue(payment.exists && payment.isHittable)
        payment.press(forDuration: 0.1)
        replaceMoneyAndSave("12.34")
        closeDebug()
        assertTotal("34.18") // Payment overrides do not rewrite earnings.
        assertText("€12.34", in: app)
        app.terminate()
        launch([])
        assertTotal("34.18")
        assertText("€12.34", in: app)
        attachScreenshot("Interactive-Debug-PaymentPersisted")
    }

    func testNativeSettingsCurrencyAndBalanceReturnNavigation() {
        launch()
        element("dashboardMenu").press(forDuration: 0.1)
        XCTAssertTrue(element("studioSettings").waitForExistence(timeout: 3))
        element("settingsCurrency").press(forDuration: 0.1)
        let usd = element("currency-USD")
        XCTAssertTrue(usd.waitForExistence(timeout: 3))
        usd.press(forDuration: 0.1)
        element("currencyDone").press(forDuration: 0.1)
        element("closeSettings").press(forDuration: 0.1)
        assertDisappeared(element("studioSettings"))
        assertText("$34.18", in: element("rewardTotal"))
        assertText("$7.51", in: app)

        let balance = element("showBalance")
        XCTAssertTrue(balance.waitForExistence(timeout: 3))
        balance.press(forDuration: 0.1)
        XCTAssertTrue(element("studioBalance").waitForExistence(timeout: 3))
        assertText("USD", in: app)
        let back = element("studioBack")
        XCTAssertTrue(back.exists && back.isHittable)
        back.press(forDuration: 0.1)
        assertDisappeared(element("studioBalance"))
        assertText("$34.18", in: element("rewardTotal"))
        attachScreenshot("Interactive-Settings-CurrencyAndBalance")
    }

    func testRecordedSetupLoadingJourneyReachesDocumentAndReturnsWithValuesIntact() {
        launch(["-studio-profile", "empty", "-studio-reset", "-studio-show-setup"])
        assertTotal("0.00")
        element("startPaymentSetup").press(forDuration: 0.1)
        let verify = element("setupVerify")
        XCTAssertTrue(verify.waitForExistence(timeout: 7))
        verify.press(forDuration: 0.1)
        let next = element("setupDocumentNext")
        XCTAssertTrue(next.waitForExistence(timeout: 7))
        XCTAssertTrue(element("setupCountry").exists)
        element("studioBack").press(forDuration: 0.1)
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        element("studioBack").press(forDuration: 0.1)
        assertDisappeared(element("studioSetup"))
        assertTotal("0.00")
    }

    func testSingleDebugEditUpdatesTheChartTotalAndPersistsAfterRelaunch() {
        launch()
        openDebug()
        openDebugSubpage("debugAllBars")
        let field = element("debug-standard-2026-03-01")
        let form = element("debugAllBarsForm")
        for _ in 0..<8 {
            if field.exists && field.isHittable { break }
            form.swipeUp()
        }
        XCTAssertTrue(field.exists && field.isHittable, "The first day's standard amount must be editable")
        let current = field.value as? String ?? "0.86"
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.1)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "10.00")
        closeDebug()
        assertTotal("43.32")
        assertText("€13.00", in: element("reward-bar-1"))
        assertText("€10.00", in: element("reward-bar-1"))
        attachScreenshot("Interactive-Debug-EditedChart")

        app.terminate()
        launch([]) // Preserve the saved values; do not pass the reset flag.
        assertTotal("43.32")
        assertText("€13.00", in: element("reward-bar-1"))
        attachScreenshot("Interactive-Debug-PersistedAfterRelaunch")
    }

    func testDraggingTheMonthWheelChangesTheSelectedMonthAndRewards() throws {
        launch()
        assertTotal("34.18")
        element("selectPeriod").press(forDuration: 0.1)
        let confirm = element("confirmMonth")
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        let column = element("monthColumn")
        XCTAssertTrue(column.waitForExistence(timeout: 3))
        XCTAssertEqual(column.value as? String, "mars")

        let start = column.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let end = column.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = column.value as? String else { return false }
            return value != "mars"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
                       "Dragging the native column must change its selected month")

        // Read the actual snapped row, so legitimate native deceleration does
        // not make this test depend on landing on one predetermined month.
        let selected = try XCTUnwrap(column.value as? String).lowercased()
        let expected: [String: (amount: String, firstDate: String)] = [
            "janvier": ("0.20", "1 janv. 2026"),
            "février": ("100.46", "1 févr. 2026"),
            "mars": ("34.18", "1 mars 2026"),
            "avril": ("126.89", "1 avr. 2026"),
            "mai": ("101.48", "1 mai 2026"),
            "juin": ("105.40", "1 juin 2026"),
            "juillet": ("34.72", "1 juil. 2026"),
            "août": ("7.50", "1 août 2026"),
            "septembre": ("0.00", "1 sept. 2026"),
            "octobre": ("0.00", "1 oct. 2026"),
            "novembre": ("0.00", "1 nov. 2026"),
            "décembre": ("0.00", "1 déc. 2026")
        ]
        let value = try XCTUnwrap(expected[selected], "The wheel must expose a real French month")
        XCTAssertNotEqual(selected, "mars")
        attachScreenshot("Interactive-MonthWheel-Selected-\(selected)")
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertTotal(value.amount)
        assertText(value.firstDate, in: app)
        attachScreenshot("Interactive-MonthWheel-Confirmed-\(selected)")
    }

    func testManualCalendarSelectionRequiresTwoDatesAndAppliesTheirRange() {
        launch()
        openCalendar()
        let confirm = element("confirmDateRange")
        XCTAssertFalse(confirm.isEnabled, "No dates have been chosen")
        let first = element("calendar-2026-10-05")
        let last = element("calendar-2026-10-12")
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertTrue(first.isHittable && last.isHittable, "Both October dates are visible in the calendar")
        first.press(forDuration: 0.1)
        XCTAssertFalse(confirm.isEnabled, "One endpoint is insufficient")
        last.press(forDuration: 0.1)
        XCTAssertTrue(confirm.isEnabled, "Both endpoints complete the range")
        attachScreenshot("Interactive-Calendar-Manual-Oct5-Oct12")
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertText("5 oct. 2026 - 12 oct. 2026", in: app)
        assertTotal("0.00")
        attachScreenshot("Interactive-Calendar-Manual-Confirmed")
    }

    func testRightmostAndLowestPlotTouchesSelectTheirVisibleDays() throws {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18",
                "-reference-month", "10"])
        try XCTSkipUnless(app.frame.width >= 440, "Native iPhone 17 Pro Max plot-edge regression")
        assertTotal("1,942.84")
        let chart = element("reward-chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 3))
        let chartFrame = chart.frame
        // Capture real category centers before inspection can enlarge the AX
        // chart union. Every event below is a physical 100 ms screen press.
        var points: [(day: Int, point: CGPoint)] = []
        for day in [29, 30, 31] {
            let bar = element("reward-bar-\(day)")
            XCTAssertTrue(bar.waitForExistence(timeout: 3))
            points.append((day, CGPoint(x: bar.frame.midX, y: bar.frame.midY)))
        }
        let lastX = try XCTUnwrap(points.last?.point.x)
        points.append((31, CGPoint(x: lastX, y: chartFrame.minY + 154)))
        var middleTooltipY: CGFloat?
        for (index, sample) in points.enumerated() {
            XCTAssertTrue(chartFrame.contains(sample.point), "The event must remain in the displayed chart")
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: sample.point.x, dy: sample.point.y))
                .press(forDuration: 0.1)
            let tooltip = element("reward-tooltip")
            assertText("\(sample.day) oct.", in: tooltip)
            assertTotal("1,942.84")
            if index == 2 { middleTooltipY = tooltip.frame.minY }
            if index == 3 {
                // A stale 31 October label alone would pass if the lower press
                // were ignored. Its panel must follow the actual vertical move.
                let priorY = try XCTUnwrap(middleTooltipY)
                let delta = sample.point.y - points[2].point.y
                let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    tooltip.exists && abs(tooltip.frame.minY - priorY - delta) <= 0.34
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 4), .completed)
            }
        }
        attachScreenshot("Plot-Rightmost-Day-And-Lower-Edge-Inspection")
    }

    func testPerformanceOpensItsAutomaticPanelAndKeepsDashboardInspectionIndependent() throws {
        // This synthetic November endpoint supplies a discriminating total for
        // navigation/data isolation. It is not a source-video bar-height fixture.
        let november = #"[{"id":"2026-11-17","standard":0,"additional":428.05}]"#
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18",
                "-reference-month", "10", "-chart-replay-events", "[]", "-chart-replay-entries", november])
        try XCTSkipUnless(app.frame.width >= 440, "Independent native Performance presentation targets iPhone 17 Pro Max")
        assertTotal("1,942.84")
        tapBar(31)
        let dashboardTooltip = element("reward-tooltip")
        assertText("31 oct.", in: dashboardTooltip)
        var previousFrame: CGRect?
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard dashboardTooltip.exists else { return false }
            let frame = dashboardTooltip.frame
            defer { previousFrame = frame }
            return previousFrame == frame
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 4), .completed)
        let originalFrame = dashboardTooltip.frame, originalLabel = dashboardTooltip.label

        element("showPerformance").press(forDuration: 0.1)
        let page = element("studioPerformancePage")
        XCTAssertTrue(page.waitForExistence(timeout: 6))
        assertText("1,942.84", in: element("performanceRewardTotal"))
        let performanceTooltip = page.descendants(matching: .any).matching(identifier: "reward-tooltip").firstMatch
        // No reference-tooltip argument and no chart tap on this destination:
        // its first populated frame must inspect the latest October day itself.
        assertText("31 oct.", in: performanceTooltip)
        let next = page.buttons["Période suivante"].firstMatch
        XCTAssertTrue(next.exists && next.isEnabled)
        next.press(forDuration: 0.1)
        assertText("528.36", in: element("performanceRewardTotal"))
        assertText("17 nov.", in: performanceTooltip)
        assertText("1 nov. 2026 - 17 nov. 2026", in: page)
        element("studioBack").press(forDuration: 0.1)
        assertDisappeared(page)

        assertTotal("1,942.84")
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)
        let restored = element("reward-tooltip")
        assertText("31 oct.", in: restored)
        XCTAssertEqual(restored.label, originalLabel, "Performance navigation must preserve the inspected dashboard record and every displayed component")
        let returnedToAnchor = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard restored.exists else { return false }
            return abs(restored.frame.minX - originalFrame.minX) <= 0.34
                && abs(restored.frame.minY - originalFrame.minY) <= 0.34
                && abs(restored.frame.width - originalFrame.width) <= 0.34
                && abs(restored.frame.height - originalFrame.height) <= 0.34
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedToAnchor], timeout: 4), .completed,
                       "Returning must restore the original manual panel anchor to within one native pixel")
        attachScreenshot("Performance-Independent-Period-And-Dashboard-Inspection")
    }

    func testPerformanceCalendarRangeDoesNotReplaceDashboardPeriodOrPersistItsSelection() throws {
        let november = #"[{"id":"2026-11-17","standard":0,"additional":428.05}]"#
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18",
                "-reference-month", "10", "-chart-replay-events", "[]", "-chart-replay-entries", november])
        try XCTSkipUnless(app.frame.width >= 440, "Independent native Performance presentation targets iPhone 17 Pro Max")
        assertTotal("1,942.84")
        // Warm both neighboring dashboard periods; destination-local loading
        // caches are checked at model level, without fragile 250 ms UI polling.
        app.buttons["Période précédente"].firstMatch.press(forDuration: 0.1)
        assertTotal("261.77")
        app.buttons["Période suivante"].firstMatch.press(forDuration: 0.1)
        assertTotal("1,942.84")
        app.buttons["Période suivante"].firstMatch.press(forDuration: 0.1)
        assertTotal("528.36")
        app.buttons["Période précédente"].firstMatch.press(forDuration: 0.1)
        assertTotal("1,942.84")

        element("showPerformance").press(forDuration: 0.1)
        let page = element("studioPerformancePage")
        XCTAssertTrue(page.waitForExistence(timeout: 6))
        assertText("1,942.84", in: element("performanceRewardTotal"))
        openCalendar()
        let confirm = element("confirmDateRange")
        XCTAssertFalse(confirm.isEnabled)
        element("datePreset-7").press(forDuration: 0.1)
        XCTAssertTrue(confirm.isEnabled)
        confirm.press(forDuration: 0.1)
        assertDisappeared(confirm)
        assertText("11 nov. 2026 - 17 nov. 2026", in: page)
        assertText("428.05", in: element("performanceRewardTotal"))
        element("studioBack").press(forDuration: 0.1)
        assertDisappeared(page)
        assertTotal("1,942.84")
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)

        app.terminate()
        // Do not supply reset, month, custom-range or entry arguments here:
        // the stored dashboard selection and original amounts must survive.
        launch(["-studio-profile", "creator", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18"])
        assertTotal("1,942.84")
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)
        app.buttons["Période suivante"].firstMatch.press(forDuration: 0.1)
        assertTotal("528.36")
        attachScreenshot("Performance-Calendar-Local-And-Saved-Dashboard-Unchanged")
    }

    func testPerformanceReopensWithoutLosingTheSavedDashboardAmounts() throws {
        launch(["-studio-profile", "creator", "-studio-reset", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18",
                "-reference-month", "10"])
        try XCTSkipUnless(app.frame.width >= 440, "Native iPhone 17 Pro Max opening lifecycle")
        assertTotal("1,942.84")
        let savedLastDay = element("reward-bar-31").label

        func openPerformance() -> XCUIElement {
            element("showPerformance").press(forDuration: 0.1)
            let page = element("studioPerformancePage")
            XCTAssertTrue(page.waitForExistence(timeout: 6))
            assertText("1,942.84", in: element("performanceRewardTotal"))
            let tooltip = page.descendants(matching: .any).matching(identifier: "reward-tooltip").firstMatch
            assertText("31 oct.", in: tooltip)
            XCTAssertEqual(tooltip.label, savedLastDay, "Automatic inspection must retain every saved day component")
            return page
        }

        // No reference-tooltip, injected touch or period-replay arguments:
        // both entries must create their own opening and automatic inspection.
        let firstPage = openPerformance()
        let firstTooltip = firstPage.descendants(matching: .any).matching(identifier: "reward-tooltip").firstMatch
        let firstAnchor = firstTooltip.frame
        // These real controls update the visible hosting controller after the
        // opening masks have ceased handling interaction.
        firstPage.buttons["Période précédente"].firstMatch.press(forDuration: 0.1)
        assertText("261.77", in: element("performanceRewardTotal"))
        assertText("30 sept.", in: firstTooltip)
        firstPage.buttons["Période suivante"].firstMatch.press(forDuration: 0.1)
        assertText("1,942.84", in: element("performanceRewardTotal"))
        assertText("31 oct.", in: firstTooltip)
        firstPage.buttons["Période suivante"].firstMatch.press(forDuration: 0.1)
        assertText("100.31", in: element("performanceRewardTotal"))
        assertText("17 nov.", in: firstTooltip)
        element("studioBack").press(forDuration: 0.1)
        assertDisappeared(firstPage)
        assertTotal("1,942.84")
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)
        XCTAssertEqual(element("reward-bar-31").label, savedLastDay)

        let reopenedPage = openPerformance()
        let reopenedTooltip = reopenedPage.descendants(matching: .any).matching(identifier: "reward-tooltip").firstMatch
        let stable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard reopenedTooltip.exists else { return false }
            let frame = reopenedTooltip.frame
            return abs(frame.minX - firstAnchor.minX) <= 0.34
                && abs(frame.minY - firstAnchor.minY) <= 0.34
                && abs(frame.width - firstAnchor.width) <= 0.34
                && abs(frame.height - firstAnchor.height) <= 0.34
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [stable], timeout: 4), .completed,
                       "A fresh opening must restore the same automatic anchor without stale masks or inspection")
        element("studioBack").press(forDuration: 0.1)
        assertDisappeared(reopenedPage)
        assertTotal("1,942.84")

        app.terminate()
        // Keep only the deterministic clock/profile. No reset, requested month,
        // reference tooltip or replacement records may restore the saved data.
        launch(["-studio-profile", "creator", "-studio-welcome-hidden",
                "-reference-date", "2026-11-17", "-reference-today", "2026-11-18"])
        assertTotal("1,942.84")
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)
        XCTAssertEqual(element("reward-bar-31").label, savedLastDay)
        attachScreenshot("Performance-Reopened-And-Saved-Dashboard-Amounts")
    }
}

/// Run this class alone to produce all 13 reference screenshots as xcresult
/// attachments: -only-testing:RewardsDashboardUITests/ReferenceScreenshotTests
@MainActor
final class ReferenceScreenshotTests: DashboardUITestCase {
    func testCaptureReferenceScreenshots() {
        let captures: [(String, [String], Int?, Bool)] = [
            ("IMG_4966", ["-reference-month", "10"], nil, false),
            ("IMG_4967", ["-reference-month", "3"], nil, false),
            ("IMG_4968", ["-reference-month", "3"], 1, false),
            ("IMG_4969", ["-reference-month", "3"], 18, false),
            ("IMG_4970", ["-reference-month", "3"], 10, false),
            ("IMG_4971", ["-reference-month", "3"], 29, false),
            ("IMG_4972", ["-reference-year"], nil, true),
            ("IMG_4973", ["-reference-year"], 4, true),
            ("IMG_4974", ["-reference-year"], 7, true),
            ("IMG_4975", ["-reference-year", "-reference-calendar"], nil, true),
            ("IMG_4976", ["-reference-year", "-reference-calendar", "-reference-preset", "7"], nil, true),
            ("IMG_4977", ["-reference-year", "-reference-calendar", "-reference-preset", "30"], nil, true),
            ("IMG_4978", ["-reference-month", "3"], 31, false)
        ]
        for (title, arguments, bar, yearly) in captures {
            XCTContext.runActivity(named: title) { _ in
                launch(["-reference-reset"] + arguments)
                if let bar {
                    tapBar(bar, yearly: yearly)
                    XCTAssertTrue(element("reward-tooltip").waitForExistence(timeout: 3))
                }
                if title == "IMG_4978" {
                    element("selectPeriod").press(forDuration: 0.1)
                    XCTAssertTrue(element("confirmMonth").waitForExistence(timeout: 3))
                }
                if arguments.contains("-reference-calendar") {
                    XCTAssertTrue(element("confirmDateRange").waitForExistence(timeout: 3))
                }
                attachScreenshot(title)
                app.terminate()
            }
        }
    }
}

@MainActor
final class NovemberDemoUITests: DashboardUITestCase {
    func testPaymentInformationOpensDetails() {
        app.launchArguments = ["-november-demo"]
        app.launchEnvironment["AppleLanguages"] = "(fr)"
        app.launchEnvironment["AppleLocale"] = "fr_FR"
        app.launch()

        let paymentInfo = app.buttons["À propos des paiements"]
        XCTAssertTrue(paymentInfo.waitForExistence(timeout: 8))
        attachScreenshot("Payment-Information-Corrected")
        paymentInfo.tap()

        XCTAssertTrue(app.staticTexts["Informations"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Les récompenses sont calculées à la fin de chaque mois")
        ).firstMatch.exists)
    }

    func testNovemberDashboardShowsOrdinaryRewardsAndKeepsDatesInSync() {
        app.launchArguments = ["-november-demo"]
        app.launchEnvironment["AppleLanguages"] = "(fr)"
        app.launchEnvironment["AppleLocale"] = "fr_FR"
        app.launch()
        XCTAssertTrue(element("dashboardMenu").waitForExistence(timeout: 8))

        assertTotal("€7,438.62")
        assertText("Dernière mise à jour : 29 nov.", in: app)
        assertText("1 nov. 2026 - 29 nov. 2026", in: app)
        assertText("€720.92", in: app)
        assertText("€6,717.70", in: app)
        XCTAssertFalse(element("specialRewardLegend").exists)
        let delta = element("rewardDelta")
        assertText("€72.06", in: delta)
        assertText("(29 nov.)", in: delta)
        XCTAssertFalse(element("reward-tooltip").exists, "The dashboard opens with the full demonstration chart visible")
        attachScreenshot("November-Demo-Dashboard")

        let chart = element("reward-chart")
        assertText("€214.26", in: element("reward-bar-1"))
        assertText("€698.46", in: element("reward-bar-10"))
        assertText("€235.76", in: element("reward-bar-22"))
        XCTAssertFalse(element("reward-bar-30").exists)
        let day = element("reward-bar-29")
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        assertText("€72.06", in: day)
        XCTAssertFalse(day.label.contains("contenu spécial"))
        let dayCenter = CGPoint(x: day.frame.midX, y: day.frame.midY)
        XCTAssertTrue(chart.frame.contains(dayCenter))
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: dayCenter.x, dy: dayCenter.y))
            .press(forDuration: 0.1)
        let tooltip = element("reward-tooltip")
        assertText("29 nov.", in: tooltip)
        assertText("€72.06", in: tooltip)
        assertText("€4.10", in: tooltip)
        assertText("€67.96", in: tooltip)
        XCTAssertFalse(tooltip.label.contains("contenu spécial"))
        attachScreenshot("November-Demo-Day-29-Inspection")

        let next = app.buttons["Période suivante"]
        XCTAssertFalse(next.isEnabled)
        app.buttons["Période précédente"].tap()
        assertText("1 oct. 2026 - 31 oct. 2026", in: app)
        assertTotal("€6,083.41")
        next.tap()
        assertTotal("€7,438.62")

        element("showPerformance").tap()
        let performance = element("studioPerformancePage")
        XCTAssertTrue(performance.waitForExistence(timeout: 12))
        assertText("€7,438.62", in: element("performanceRewardTotal"))
        assertText("Dernière mise à jour : 29 nov.", in: app)
        assertText("1 nov. 2026 - 29 nov. 2026", in: app)
        assertText("Calcul des récompenses", in: app)
        assertText("€1.26", in: app)
        assertText("5.9M", in: app)
        attachScreenshot("November-Demo-Performance")
        element("studioBack").tap()
        assertDisappeared(performance)
        assertTotal("€7,438.62")

        openCalendar()
        let unavailable = element("calendar-2026-11-30")
        assertText("indisponible", in: unavailable)
        confirmPreset("7")
        assertText("23 nov. 2026 - 29 nov. 2026", in: app)
        assertTotal("€488.32")

        openCalendar()
        confirmPreset("all")
        assertText("1 août 2026 - 29 nov. 2026", in: app)
        assertTotal("€20,964.64")
        attachScreenshot("November-Demo-Cross-Month")

        app.buttons["Par an"].tap()
        assertText("1 janv. 2026 - 31 oct. 2026", in: app)
        assertTotal("€13,526.02")
        attachScreenshot("November-Demo-Annual")
        assertText("Créditée le 15 nov. 2026", in: app)
        assertText("Créditée le 15 oct. 2026", in: app)
        assertText("€6,083.41", in: app)
        assertText("€4,157.68", in: app)
        let showBalance = element("showBalance")
        if !showBalance.isHittable { app.swipeUp() }
        showBalance.tap()
        let previous = app.buttons["Paiements précédents"]
        XCTAssertTrue(previous.waitForExistence(timeout: 8))
        previous.tap()
        assertText("octobre 2026", in: app)
        assertText("septembre 2026", in: app)
        assertText("€6,083.41", in: app)
        assertText("€4,157.68", in: app)
        assertText("août 2026", in: app)
        assertText("Créditée le 15 sept. 2026", in: app)
        assertText("€3,284.93", in: app)
        attachScreenshot("November-Demo-Payment-History")
    }

    private func confirmPreset(_ id: String) {
        let preset = element("datePreset-\(id)")
        let confirm = element("confirmDateRange")
        preset.tap()
        if !confirm.isEnabled { preset.tap() }
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        assertDisappeared(confirm)
    }

    func testOpeningAndClosingNovemberDemoPreservesSavedDashboardEdits() {
        launch()
        assertTotal("€34.18")
        openDebug()
        element("debugPeriod-total").press(forDuration: 0.1)
        replaceMoneyAndSave("39.71")
        closeDebug()
        assertTotal("€39.71")

        openDebug()
        openDebugSubpage("openNovemberDemo")
        assertTotal("€7,438.62")
        assertText("Dernière mise à jour : 29 nov.", in: app)

        openDebug()
        openDebugSubpage("closeNovemberDemo")
        assertTotal("€39.71")
        assertText("1 mars 2026 - 31 mars 2026", in: app)

        app.terminate()
        launch(["-reference-month", "3"])
        assertTotal("€39.71")
    }
}

@MainActor final class DashboardViewportUITests: DashboardUITestCase {
    private var designScale: CGFloat { min(app.frame.width / 428, 1) }
    // Measured native17 controls start54pt; their glyphs remain below the Island.
    private var expectedTop: CGFloat { app.frame.width > 430 ? 54 : 44 }

    private func assertHeaderFits(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 12), file: file, line: line)
        XCTAssertTrue(control.isHittable, file: file, line: line)
        XCTAssertGreaterThanOrEqual(control.frame.minY, expectedTop - 1, file: file, line: line)
        XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.maxX + 1, file: file, line: line)
    }

    func testDashboardHeaderAndTouchInspectionFitBothDeviceSizes() {
        launch()
        assertHeaderFits(element("dashboardBackDebug"))
        assertHeaderFits(element("dashboardMenu"))
        let chart = element("reward-chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(chart.frame.minX, 0)
        XCTAssertLessThanOrEqual(chart.frame.maxX, app.frame.maxX)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)).press(forDuration: 0.12)
        let tooltip = element("reward-tooltip")
        XCTAssertTrue(tooltip.waitForExistence(timeout: 3))
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            tooltip.frame.minX >= 10 * self.designScale && tooltip.frame.maxX <= self.app.frame.maxX - 10 * self.designScale
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 3), .completed)
        assertTotal("34.18")
        attachScreenshot("Viewport-Dashboard-Inspection")
    }

    func testDateAndMonthActionsStayAboveTheHomeIndicator() {
        launch()
        element("selectPeriod").tap()
        let month = element("confirmMonth")
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        XCTAssertTrue(month.isHittable)
        XCTAssertLessThanOrEqual(month.frame.maxY, app.frame.maxY - 33)
        attachScreenshot("Viewport-MonthPicker")
        month.tap()
        assertDisappeared(month)
        assertTotal("34.18")
        openCalendar()
        element("datePreset-7").tap()
        let date = element("confirmDateRange")
        XCTAssertTrue(date.isEnabled && date.isHittable)
        XCTAssertLessThanOrEqual(date.frame.maxY, app.frame.maxY - 33)
        attachScreenshot("Viewport-Calendar")
    }

    func testPerformanceBalanceAndDebugRemainAccessibleWithoutEditingAmounts() {
        launch()
        element("showPerformance").tap()
        let page = element("studioPerformancePage")
        XCTAssertTrue(page.waitForExistence(timeout: 12))
        assertHeaderFits(element("studioBack"))
        XCTAssertTrue(element("performanceRewardTotal").waitForExistence(timeout: 12))
        attachScreenshot("Viewport-Performance")
        element("studioBack").tap()
        assertDisappeared(page)
        assertTotal("34.18")
        element("showBalance").tap()
        let balance = element("studioBalance")
        XCTAssertTrue(balance.waitForExistence(timeout: 12))
        assertHeaderFits(element("studioBack"))
        assertHeaderFits(element("balanceOptions"))
        attachScreenshot("Viewport-Balance")
        element("studioBack").tap()
        assertDisappeared(balance)
        assertTotal("34.18")
        openDebug()
        XCTAssertTrue(element("debugGraphPreview").exists)
        XCTAssertTrue(element("debugPeriod-total").exists)
        attachScreenshot("Viewport-NativeDebug")
        element("debugDone").tap()
        assertDisappeared(element("debugDone"))
        assertTotal("34.18")
    }
}
