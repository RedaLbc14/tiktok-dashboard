import XCTest
@testable import RewardsDashboard

@MainActor
final class LiveCalendarTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func instant(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    private func makeStore() -> (RewardsStore, UserDefaults) {
        let suite = "LiveCalendarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = RewardsStore(defaults: defaults, loadSaved: false)
        store.entries = []
        return (store, defaults)
    }

    func testSameInstantUsesThePhonesCivilDateInParisTokyoAndLosAngeles() {
        let (store, _) = makeStore()
        let now = instant("2026-11-13T16:30:00Z")
        let cases = [
            ("Europe/Paris", "2026-11-13", "2026-11-12"),
            ("Asia/Tokyo", "2026-11-14", "2026-11-13"),
            ("America/Los_Angeles", "2026-11-13", "2026-11-12")
        ]
        for (zone, today, yesterday) in cases {
            store.useLiveCalendar(now: now, timeZone: TimeZone(identifier: zone)!, selectCurrentPeriod: true)
            XCTAssertEqual(store.currentDateID, today, zone)
            XCTAssertEqual(store.effectiveReferenceDate, yesterday, zone)
            XCTAssertEqual(store.referenceYear, 2026)
            XCTAssertEqual(store.referenceMonth, 11)
        }
    }

    func testParisMidnightAdvancesFreshnessAndInvalidatesPreviouslyReadTotals() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-11-12", standard: 1, additional: 2)
        store.updateEntry(id: "2026-11-13", standard: 3, additional: 4)
        store.useLiveCalendar(now: instant("2026-11-13T22:59:59Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.effectiveReferenceDate, "2026-11-12")
        XCTAssertEqual(store.total, 3)
        let datedAmounts = store.entries

        store.useLiveCalendar(now: instant("2026-11-13T23:00:00Z"), timeZone: paris)

        XCTAssertEqual(store.currentDateID, "2026-11-14")
        XCTAssertEqual(store.effectiveReferenceDate, "2026-11-13")
        XCTAssertEqual(store.total, 10, "A cached period must include the newly completed day")
        XCTAssertEqual(store.latestIncrease, 7)
        XCTAssertEqual(store.latestIncreaseDateLabel, "13 nov.")
        XCTAssertEqual(store.dateRangeTitle, "1 nov. 2026 - 13 nov. 2026")
        XCTAssertEqual(store.entries, datedAmounts, "Advancing midnight must not move or rewrite money")
    }

    func testSpringDaylightSavingUsesThePreviousCivilDayRatherThan86400Seconds() {
        let (store, _) = makeStore()
        store.useLiveCalendar(now: instant("2026-03-29T22:30:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.currentDateID, "2026-03-30")
        XCTAssertEqual(store.effectiveReferenceDate, "2026-03-29")
        XCTAssertEqual(store.referenceDay, 29)

        let start = instant("2026-03-28T23:00:00Z")
        let next = DashboardCalendar.nextMidnight(after: start, timeZone: paris)
        XCTAssertEqual(next, instant("2026-03-29T22:00:00Z"))
        XCTAssertEqual(next.timeIntervalSince(start), 23 * 60 * 60)
    }

    func testAutumnRepeatedHourDoesNotAdvanceADayAndSchedulesThe25HourDay() {
        let (store, _) = makeStore()
        store.useLiveCalendar(now: instant("2026-10-25T00:30:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.currentDateID, "2026-10-25")
        XCTAssertEqual(store.effectiveReferenceDate, "2026-10-24")
        store.useLiveCalendar(now: instant("2026-10-25T01:30:00Z"), timeZone: paris)
        XCTAssertEqual(store.currentDateID, "2026-10-25")
        XCTAssertEqual(store.effectiveReferenceDate, "2026-10-24")

        let start = instant("2026-10-24T22:00:00Z")
        let next = DashboardCalendar.nextMidnight(after: start, timeZone: paris)
        XCTAssertEqual(next, instant("2026-10-25T23:00:00Z"))
        XCTAssertEqual(next.timeIntervalSince(start), 25 * 60 * 60)
    }

    func testLatestMonthFollowsYesterdayAcrossMonthEndWithoutReassigningMoney() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-11-30", standard: 12.34, additional: 33.33)
        store.useLiveCalendar(now: instant("2026-11-30T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.selectedMonth, 11)
        XCTAssertEqual(store.total, 0)

        store.useLiveCalendar(now: instant("2026-12-01T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.effectiveReferenceDate, "2026-11-30")
        XCTAssertEqual(store.selectedMonth, 11, "On the first of December yesterday still belongs to November")
        XCTAssertEqual(store.total, 45.67)
        XCTAssertEqual(store.dateRangeTitle, "1 nov. 2026 - 30 nov. 2026")

        store.useLiveCalendar(now: instant("2026-12-02T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.selectedYear, 2026)
        XCTAssertEqual(store.selectedMonth, 12)
        XCTAssertEqual(store.total, 0)
        XCTAssertEqual(store.entries.first { $0.id == "2026-11-30" }?.total, 45.67)
        XCTAssertFalse(store.entries.contains { $0.id.hasPrefix("2026-12-") })
    }

    func testJanuaryFirstClosesDecemberAndJanuarySecondStartsAnEmptyAnnualPeriod() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-12-31", standard: 10, additional: 20)
        store.updateEntry(id: "2027-01-01", standard: 3, additional: 4)
        store.useLiveCalendar(now: instant("2027-01-01T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.period = .year
        XCTAssertEqual(store.effectiveReferenceDate, "2026-12-31")
        XCTAssertEqual(store.selectedYear, 2026)
        XCTAssertEqual(store.effectiveAnnualEndMonth, 12)
        XCTAssertEqual(store.total, 30)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2026 - 31 déc. 2026")

        store.useLiveCalendar(now: instant("2027-01-02T12:00:00Z"), timeZone: paris)

        XCTAssertEqual(store.effectiveReferenceDate, "2027-01-01")
        XCTAssertEqual(store.selectedYear, 2027)
        XCTAssertEqual(store.effectiveAnnualEndMonth, 0)
        XCTAssertEqual(store.total, 0, "January has no closed month yet")
        XCTAssertTrue(store.visibleEntries.allSatisfy { $0.total == 0 })
        XCTAssertFalse(store.dateRangeTitle.contains("2026"), "An empty year must not end in the preceding year")
        XCTAssertEqual(store.entries.first { $0.id == "2027-01-01" }?.total, 7)
    }

    func testFebruaryFirstAndLeapDayCloseTheCorrectMonths() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2027-01-31", standard: 1.23, additional: 4.56)
        store.updateEntry(id: "2027-02-01", standard: 7, additional: 8)
        store.useLiveCalendar(now: instant("2027-02-01T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.period = .year
        XCTAssertEqual(store.effectiveReferenceDate, "2027-01-31")
        XCTAssertEqual(store.effectiveAnnualEndMonth, 1)
        XCTAssertEqual(store.total, 5.79)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2027 - 31 janv. 2027")

        store.period = .month
        store.useLiveCalendar(now: instant("2028-03-01T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.effectiveReferenceDate, "2028-02-29")
        XCTAssertEqual(store.selectedYear, 2028)
        XCTAssertEqual(store.selectedMonth, 2)
        XCTAssertEqual(store.visibleEntries.count, 29)
        XCTAssertEqual(store.visibleEntries.last?.id, "2028-02-29")
        store.period = .year
        XCTAssertEqual(store.effectiveAnnualEndMonth, 2)
    }

    func testHistoricalMonthAndYearRemainSelectedWhileGlobalFreshnessAdvances() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-09-30", standard: 9, additional: 1)
        store.updateEntry(id: "2026-11-14", standard: 2, additional: 3)
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.selectedMonth = 9

        store.useLiveCalendar(now: instant("2026-11-15T12:00:00Z"), timeZone: paris)

        XCTAssertEqual(store.selectedMonth, 9)
        XCTAssertEqual(store.dateRangeTitle, "1 sept. 2026 - 30 sept. 2026")
        XCTAssertEqual(store.shortReferenceDate, "14 nov.")
        XCTAssertEqual(store.total, 10)
        XCTAssertFalse(store.showingLatestMonth)
        XCTAssertEqual(store.latestDayEntry?.total, 5, "The global latest-day value is independent from historical selection")

        store.period = .year
        store.selectedYear = 2025
        store.useLiveCalendar(now: instant("2027-01-02T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.selectedYear, 2025)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2025 - 31 déc. 2025")
    }

    func testFutureAmountsSurvivePersistenceButStayZeroUntilTheirDayCompletes() {
        let (store, defaults) = makeStore()
        store.updateEntry(id: "2026-11-13", standard: 1.23, additional: 2.34)
        store.updateEntry(id: "2026-11-14", standard: 9.87, additional: 6.54)
        store.updateEntry(id: "2026-11-30", standard: 50, additional: 60)
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(store.total, 3.57)
        XCTAssertEqual(store.visibleEntries.count, 30, "The whole month remains available for chart inspection")
        XCTAssertEqual(store.visibleEntries.first { $0.id == "2026-11-14" }?.total, 0)
        XCTAssertEqual(store.visibleEntries.first { $0.id == "2026-11-30" }?.total, 0)
        XCTAssertEqual(store.dateRangeTitle, "1 nov. 2026 - 13 nov. 2026")
        let savedAmounts = store.entries
        let oldMaximum = store.chartMaximum

        let restored = RewardsStore(defaults: defaults)
        restored.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        XCTAssertEqual(restored.entries, savedAmounts)
        XCTAssertEqual(restored.total, 3.57)
        restored.useLiveCalendar(now: instant("2026-11-15T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(restored.total, 19.98)
        XCTAssertEqual(restored.latestDayEntry?.total, 16.41)
        XCTAssertEqual(restored.visibleEntries.first { $0.id == "2026-11-14" }?.total, 16.41)
        XCTAssertGreaterThan(restored.chartMaximum, oldMaximum)
        XCTAssertEqual(restored.entries, savedAmounts)
    }

    func testMonthlyDistributionOnlyEditsCompletedDaysAndKeepsFutureOverrides() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-09-15", standard: 1, additional: 2)
        store.updateEntry(id: "2026-11-30", standard: 12.34, additional: 56.78)
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        for pattern in RewardsStore.DistributionPattern.allCases {
            store.distribute(standard: 13.01, additional: 26.03, pattern: pattern)
            XCTAssertEqual(store.standardTotal, 13.01, pattern.rawValue)
            XCTAssertEqual(store.additionalTotal, 26.03, pattern.rawValue)
            XCTAssertEqual(store.total, 39.04, pattern.rawValue)
            XCTAssertTrue(store.visibleEntries.dropFirst(13).allSatisfy { $0.total == 0 })
            XCTAssertEqual(store.entries.first { $0.id == "2026-11-30" }?.total, 69.12)
            XCTAssertEqual(store.entries.first { $0.id == "2026-09-15" }?.total, 3)
            XCTAssertFalse(store.entries.contains { ("2026-11-14"..."2026-11-29").contains($0.id) })
        }
    }

    func testAnnualDistributionKeepsTheOpenMonthFutureMonthAndOtherYearsIntact() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-11-13", standard: 10, additional: 20)
        store.updateEntry(id: "2026-12-01", standard: 30, additional: 40)
        store.updateEntry(id: "2025-12-31", standard: 50, additional: 60)
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.period = .year
        XCTAssertEqual(store.effectiveAnnualEndMonth, 10)

        store.distribute(standard: 100.01, additional: 200.02, pattern: .falling)

        XCTAssertEqual(store.total, 300.03)
        XCTAssertEqual(store.entries.first { $0.id == "2026-11-13" }?.total, 30)
        XCTAssertEqual(store.entries.first { $0.id == "2026-12-01" }?.total, 70)
        XCTAssertEqual(store.entries.first { $0.id == "2025-12-31" }?.total, 110)
        XCTAssertTrue(store.visibleEntries.suffix(2).allSatisfy { $0.total == 0 })
        store.useLiveCalendar(now: instant("2026-12-01T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.effectiveAnnualEndMonth, 11)
        XCTAssertEqual(store.total, 330.03, "November joins the annual total only after it closes")
        XCTAssertEqual(store.visibleEntries.last?.total, 0)
    }

    func testRollingPresetsAdvanceInclusivelyWhileAManualRangeStaysAbsolute() {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-10-01", standard: 1, additional: 2)
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.period = .custom
        store.customStart = "2026-11-07"
        store.customEnd = "2026-11-13"
        store.rollingDatePreset = "7"
        store.useLiveCalendar(now: instant("2026-11-15T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.customStart, "2026-11-08")
        XCTAssertEqual(store.customEnd, "2026-11-14")
        XCTAssertEqual(store.visibleEntries.count, 7)

        store.rollingDatePreset = "30"
        store.useLiveCalendar(now: instant("2026-11-16T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.customStart, "2026-10-17")
        XCTAssertEqual(store.customEnd, "2026-11-15")
        XCTAssertEqual(store.visibleEntries.count, 30)

        store.customStart = "2025-01-01"
        store.rollingDatePreset = "all"
        store.useLiveCalendar(now: instant("2026-11-17T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.customStart, "2025-01-01")
        XCTAssertEqual(store.customEnd, "2026-11-16")
        store.updateEntry(id: "2024-12-31", standard: 3, additional: 4)
        store.useLiveCalendar(now: instant("2026-11-18T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.customStart, "2024-12-31", "All dates can expand to include an older saved record")
        XCTAssertEqual(store.customEnd, "2026-11-17")

        store.rollingDatePreset = nil
        store.customStart = "2026-09-10"
        store.customEnd = "2026-09-15"
        let datedAmounts = store.entries
        store.useLiveCalendar(now: instant("2026-11-19T12:00:00Z"), timeZone: paris)
        XCTAssertEqual(store.customStart, "2026-09-10")
        XCTAssertEqual(store.customEnd, "2026-09-15")
        XCTAssertEqual(store.entries, datedAmounts)
    }
    func testPaymentMonthsAndScheduledDatesFollowTheCivilMonthAcrossNewYear() {
        let periods = DashboardCalendar.recentPayments(todayID: "2027-01-01", count: 3)
        XCTAssertEqual(periods.map(\.id), ["2026-12", "2026-11", "2026-10"])
        XCTAssertEqual(periods.first?.dueDateID, "2027-01-15")
        let november = DashboardCalendar.recentPayments(todayID: "2026-11-14", count: 2)
        XCTAssertEqual(november.map(\.id), ["2026-10", "2026-09"])
        XCTAssertEqual(november.map(\.dueDateID), ["2026-11-15", "2026-10-15"])
    }

    func testPublicationWindowIncludesTodayWhileRevenueStopsYesterday() {
        let (store, _) = makeStore()
        store.useLiveCalendar(now: instant("2026-11-14T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        let window = StudioVideoDateWindow(through: store.currentDateID)
        XCTAssertEqual(store.effectiveReferenceDate, "2026-11-13")
        XCTAssertEqual(window.startID, "2025-11-15")
        XCTAssertTrue(window.contains("2026-11-14"))
        XCTAssertFalse(window.contains("2026-11-15"))
        XCTAssertFalse(window.contains("2025-11-14"))
    }

    func testReturningFromAnnualViewAfterNewYearNeverSelectsAFutureMonth() {
        let (store, _) = makeStore()
        store.useLiveCalendar(now: instant("2026-12-31T12:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        store.period = .year
        store.useLiveCalendar(now: instant("2027-01-02T12:00:00Z"), timeZone: paris)
        store.period = .month
        XCTAssertEqual(store.selectedYear, 2027)
        XCTAssertEqual(store.selectedMonth, 1)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2027 - 1 janv. 2027")
        XCTAssertFalse(store.canMoveForward)
    }

    func testNovemberDemoRewardsSumToTheCentAndStopOnDay29() throws {
        let store = RewardsStore(novemberDemo: true)
        func cents(_ amount: Double) -> Int { Int((amount * 100).rounded()) }

        let november = store.entries.filter { $0.id.hasPrefix("2026-11-") }
        XCTAssertEqual(november.map(\.id), (1...29).map { String(format: "2026-11-%02d", $0) })
        XCTAssertTrue(november.allSatisfy { $0.total > 0 })
        XCTAssertEqual(november.map { cents($0.standard) }.reduce(0, +), 72_092)
        XCTAssertEqual(november.map { cents($0.additional) }.reduce(0, +), 671_770)
        XCTAssertEqual(store.visibleEntries.map { cents($0.total) }.reduce(0, +), 743_862)
        XCTAssertEqual(cents(store.total), 743_862)
        XCTAssertEqual(november.prefix(22).map { cents($0.total) }.reduce(0, +), 695_030)
        XCTAssertEqual(november.suffix(7).map { cents($0.total) }.reduce(0, +), 48_832)
        XCTAssertEqual(cents(store.latestIncrease), 7_206)
        XCTAssertEqual(store.latestIncreaseDateLabel, "29 nov.")
        XCTAssertEqual(november.filter { cents($0.total) == 69_846 }.map(\.id), ["2026-11-10"])
        XCTAssertEqual(november.map { cents($0.total) }.max(), 69_846)
        XCTAssertEqual(cents(november[0].total), 21_426)
        XCTAssertEqual(cents(november[7].total), 5_942)
        XCTAssertEqual(cents(november[18].total), 17_124)

        let day22 = try XCTUnwrap(november.first { $0.id == "2026-11-22" })
        XCTAssertEqual(cents(day22.total), 23_576)

        let latest = try XCTUnwrap(store.latestDayEntry)
        XCTAssertEqual(latest.id, "2026-11-29")
        XCTAssertEqual(cents(latest.standard), 410)
        XCTAssertEqual(cents(latest.additional), 6_796)
        XCTAssertEqual(cents(latest.total), 7_206)
        XCTAssertEqual(store.visibleEntries.filter { $0.total == 0 }.map(\.id), ["2026-11-30"])
        XCTAssertEqual((1...3).map { store.chartMaximum * Double($0) / 3 }, [257, 514, 771])
        XCTAssertEqual(StudioChartLayout.maximum(store.visibleEntries), store.chartMaximum)
        XCTAssertEqual(store.dateRangeTitle, "1 nov. 2026 - 29 nov. 2026")
        XCTAssertFalse(store.canMoveForward)

        let studio = StudioStore(defaults: nil)
        let payments = DashboardCalendar.recentPayments(todayID: store.currentDateID, count: 3)
        XCTAssertEqual(payments.map(\.dueDateID), ["2026-11-15", "2026-10-15", "2026-09-15"])
        for (payment, expected) in zip(payments, [608_341, 415_768, 328_493]) {
            store.movePeriod(-1)
            XCTAssertEqual(store.visibleEntries.reduce(0) { $0 + cents($1.total) }, expected)
            XCTAssertEqual(cents(store.total), expected)
            XCTAssertEqual(cents(studio.paymentAmount(year: payment.year, month: payment.month, rewards: store)), expected)
        }
    }

    func testNovemberDemoDoesNotChangeSavedRewardsOrFollowTheLiveCalendar() throws {
        let (normal, defaults) = makeStore()
        normal.updateEntry(id: "2026-10-09", standard: 1.23, additional: 4.56)
        let key = "RewardsDashboard.snapshot.v1"
        let saved = try XCTUnwrap(defaults.data(forKey: key))

        let demo = RewardsStore(defaults: defaults, novemberDemo: true)
        demo.useLiveCalendar(now: instant("2027-01-01T06:00:00Z"), timeZone: paris, selectCurrentPeriod: true)
        demo.movePeriod(1)
        XCTAssertEqual(demo.effectiveReferenceDate, "2026-11-29")
        XCTAssertEqual(demo.selectedMonth, 11)
        demo.period = .year
        XCTAssertEqual(demo.dateRangeTitle, "1 janv. 2026 - 31 oct. 2026")
        XCTAssertEqual(demo.total, 13_526.02)
        XCTAssertEqual(Array(demo.visibleEntries[7...10].map(\.total)), [3_284.93, 4_157.68, 6_083.41, 0])
        demo.period = .custom
        demo.customStart = "2026-08-01"
        demo.customEnd = "2026-11-29"
        XCTAssertEqual(demo.total, 20_964.64)
        XCTAssertEqual(defaults.data(forKey: key), saved)
        XCTAssertEqual(RewardsStore(defaults: defaults).entries, normal.entries)
    }
}
